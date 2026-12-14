"""Transactional credit/prepaid ledger with explicit estimated final charges."""
from decimal import Decimal, ROUND_HALF_UP, InvalidOperation
from datetime import datetime,timezone,timedelta
from uuid import uuid4
from psycopg.types.json import Jsonb
from pricing import calculate, final_bill
from domain import final_energy

MARGIN=Decimal('.060')
Q=Decimal('.001')
class FundsError(ValueError):pass

def money(value):
    try:value=Decimal(str(value))
    except (InvalidOperation,ValueError,TypeError):raise FundsError('المبلغ غير صالح')
    if not value.is_finite() or value<0 or value>Decimal('999999999999.999') or value.as_tuple().exponent < -3:raise FundsError('المبلغ غير صالح؛ استخدم حتى ثلاث منازل عشرية')
    return value.quantize(Q)

def rounded(value):return Decimal(str(value)).quantize(Q,rounding=ROUND_HALF_UP)

def safety_budget(kw,rate):
    # 30 s maximum sample age + 30 s stop allowance. This is a reserve, not a guarantee.
    return rounded(Decimal(str(kw))*Decimal(str(rate))*Decimal(60)/3600)+Q

def wallet_row(c,wallet_id):
    row=c.execute('SELECT * FROM ev2.wallets WHERE id=%s FOR UPDATE',(wallet_id,)).fetchone()
    if not row:raise FundsError('المحفظة غير موجودة')
    return row

def available(c,row):
    held=c.execute("SELECT coalesce(sum(held_jod),0) AS held FROM ev2.wallet_holds WHERE wallet_id=%s AND state<>'settled'",(row['id'],)).fetchone()['held']
    return row['balance_jod']-held

def active_safety(c,row):
    if row.get('kind')!='employee_credit':return Decimal(0)
    return c.execute("SELECT coalesce(sum(safety_jod),0) AS reserve FROM ev2.wallet_holds WHERE wallet_id=%s AND state='active'",(row['id'],)).fetchone()['reserve']

def check_start(c,card,charger,connector,at):
    from load_manager96 import guard_start,LoadError
    try:guard_start(c,charger)
    except LoadError as exc:raise FundsError(str(exc))
    from operations import eligible,OperationError
    try:eligible(c,card)
    except OperationError as exc:raise FundsError(str(exc))
    if not card.get('wallet_id'):return None
    row=wallet_row(c,card['wallet_id'])
    from qr_charging import expire
    expire(c,row['id'])
    if c.execute("SELECT id FROM ev2.qr_starts WHERE wallet_id=%s AND state='pending' AND id<>%s",(row['id'],card.get('_qr_intent_id') or uuid4())).fetchone():raise FundsError('طلب QR جارٍ على المحفظة؛ انتظر تأكيده')
    if not row['enabled']:raise FundsError('المحفظة غير مفعلة')
    if row['kind']=='customer_prepaid':
        approved=c.execute("SELECT id FROM ev2.customers WHERE id=%s AND status='approved'",(row['customer_id'],)).fetchone()
        if not approved:raise FundsError('حساب الزبون غير معتمد')
    elif card['operator_id']!=row['operator_id']:raise FundsError('ارتباط الموظف بالمحفظة غير صحيح')
    # A completed session awaiting invoice review must not block another charge.
    # Keep the one-active-session rule for customer prepaid wallets; employee-credit
    # wallets may run multiple sessions, with all active safety reserves aggregated.
    if row['kind']=='customer_prepaid' and c.execute("""SELECT h.session_id FROM ev2.wallet_holds h
      JOIN ev2.sessions s ON s.id=h.session_id
      WHERE h.wallet_id=%s AND h.state='active' AND s.status='active'""",(row['id'],)).fetchone():
        raise FundsError('يوجد شحن نشط على محفظة الزبون؛ أنهِ الجلسة الحالية أولًا')
    plan=c.execute('SELECT * FROM ev2.tariff_versions WHERE effective_at<=%s ORDER BY effective_at DESC,id DESC LIMIT 1',(at,)).fetchone()
    if not plan:raise FundsError('لا توجد تعرفة فعالة')
    rates=[Decimal(p['price_jod']) for p in plan['periods']]
    if min(rates)<MARGIN:raise FundsError('التعرفة أقل من هامش الخدمة؛ راجع الإدارة')
    metadata=c.execute('SELECT rated_kw FROM ev2.connector_metadata WHERE charger_id=%s AND connector_id=%s',(charger,connector)).fetchone()
    if not metadata or not metadata['rated_kw'] or metadata['rated_kw']<=0:raise FundsError('أدخل القدرة القصوى الصحيحة للموصل قبل استخدام الرصيد')
    kw=Decimal(str(metadata['rated_kw']));rate=max(rates);reserve=safety_budget(kw,rate)
    if available(c,row)<=reserve+active_safety(c,row):raise FundsError('الرصيد غير كافٍ لهامش الإيقاف الآمن')
    return {'wallet':row,'max_kw':kw,'rate':rate,'reserve':reserve}

def start_hold(c,session_id,budget,at):
    if budget:
        c.execute('INSERT INTO ev2.wallet_holds(session_id,wallet_id,safety_jod,max_kw,ceiling_rate,last_meter_at) VALUES(%s,%s,%s,%s,%s,%s)',
                  (session_id,budget['wallet']['id'],budget['reserve'],budget['max_kw'],budget['rate'],at))

def points(c,session,until=None):
    until=until or datetime.now(timezone.utc)
    readings=c.execute("""SELECT sampled_at,energy_wh FROM ev2.meter_values
      WHERE charger_id=%s AND transaction_id=%s AND connector_id=%s AND energy_wh IS NOT NULL
      AND sampled_at>=%s AND sampled_at<=%s AND NOT sample ? 'phase'
      AND coalesce(sample->>'format','Raw')='Raw' AND coalesce(sample->>'location','Outlet')='Outlet'
      ORDER BY sampled_at,id""",(session['charger_id'],session['id'],session['connector_id'],session['started_at'],until)).fetchall()
    return [(session['started_at'],session['meter_start'])]+[(r['sampled_at'],r['energy_wh']) for r in readings]

def live_bill(c,session):
    context=c.execute('SELECT * FROM ev2.billing_context WHERE session_id=%s',(session['id'],)).fetchone()
    readings=points(c,session)
    if not context or not context['periods']:return {'quality':'unpriced','amount_jod':None,'reason':'missing_tariff','lines':[]}
    bill=calculate(context['periods'],readings)
    bill['final']=False
    bill['through']=readings[-1][0].isoformat()
    return bill

def accrue(c,session):
    hold=c.execute("SELECT * FROM ev2.wallet_holds WHERE session_id=%s AND state='active'",(session['id'],)).fetchone()
    if not hold:return
    wallet=wallet_row(c,hold['wallet_id'])
    readings=points(c,session)
    now=datetime.now(timezone.utc)
    bill=live_bill(c,session)
    invalid=False
    if bill['quality']=='measured':held=Decimal(bill['amount_jod'])
    else:
        # With no exact boundary reading reserve the largest tariff, never finalise interpolation.
        energy=Decimal(str(readings[-1][1]))-Decimal(str(session['meter_start']))
        # A matching Transaction.Begin repeats meterStart at the SAME timestamp.
        # calculate() deduplicates it: one distinct point cannot yet be priced.
        # Waiting for the next point is safe only for this exact review reason;
        # stale telemetry, balance limits and all invalid/conflicting meters remain gated.
        invalid=energy<0 or (bill['quality']=='needs_review' and len(readings)>1
                             and bill.get('reason')!='insufficient_readings')
        held=max(Decimal(0),energy/1000*hold['ceiling_rate']).quantize(Q,rounding=ROUND_HALF_UP)
    last=readings[-1][0]
    c.execute('UPDATE ev2.wallet_holds SET held_jod=greatest(held_jod,%s),last_meter_at=%s,updated_at=now() WHERE session_id=%s',(held,last,session['id']))
    stale=now-last>timedelta(seconds=30)
    reserve=active_safety(c,wallet) if wallet.get('kind')=='employee_credit' else hold['safety_jod']
    # Only a confirmed shortfall in available funds stops the EVSE automatically.
    # Meter anomalies, stale telemetry and wallet state changes are retained for
    # post-session review; do not interrupt a vehicle over accounting uncertainty.
    if available(c,wallet)<=reserve:
        request_budget_stop(c,session,hold,'low_balance')

def request_budget_stop(c,session,hold,reason):
    if hold['stop_command_id']:return
    live=c.execute("SELECT token FROM ev2.connections WHERE charger_id=%s AND seen_at>now()-interval '15 seconds'",(session['charger_id'],)).fetchone()
    if not live:return # offline balance remains reserved; worker can queue after reconnect
    if c.execute("SELECT id FROM ev2.commands WHERE charger_id=%s AND status IN ('pending','sending')",(session['charger_id'],)).fetchone():return
    command=uuid4()
    c.execute("INSERT INTO ev2.commands(id,charger_id,connection_token,action,payload) VALUES(%s,%s,%s,'stop',%s)",
              (command,session['charger_id'],live['token'],Jsonb({'transaction_id':session['id']})))
    c.execute('UPDATE ev2.wallet_holds SET stop_command_id=%s,stop_requested_at=now() WHERE session_id=%s',(command,session['id']))
    c.execute("INSERT INTO ev2.audit(actor,action,entity,details) VALUES('system','wallet_stop',%s,%s)",
              (str(session['id']),Jsonb({'reason':reason,'command_id':str(command)})))

def settle(c,session_id,amount,actor='system'):
    hold=c.execute('SELECT * FROM ev2.wallet_holds WHERE session_id=%s',(session_id,)).fetchone()
    if not hold:return
    wallet=wallet_row(c,hold['wallet_id'])
    if hold['state']=='settled':return
    amount=money(amount)
    if amount>0:
        c.execute("INSERT INTO ev2.wallet_ledger(id,wallet_id,kind,amount_jod,session_id,actor,reference) VALUES(%s,%s,'charge',%s,%s,%s,%s)",
                  (uuid4(),wallet['id'],amount,session_id,actor,'session:'+str(session_id)))
        # Any physical overshoot is recorded, even a negative balance; it is never hidden.
        c.execute('UPDATE ev2.wallets SET balance_jod=balance_jod-%s WHERE id=%s',(amount,wallet['id']))
    c.execute("UPDATE ev2.wallet_holds SET state='settled',held_jod=0,updated_at=now() WHERE session_id=%s",(session_id,))

def finish_session(c,session,bill):
    hold=c.execute('SELECT * FROM ev2.wallet_holds WHERE session_id=%s',(session['id'],)).fetchone()
    if not hold:return
    wallet_row(c,hold['wallet_id'])
    if bill and bill['quality'] in ('measured','estimated') and bill['amount_jod'] is not None:
        settle(c,session['id'],bill['amount_jod'])
    else:
        if session.get('energy_kwh') is not None:
            held=rounded(max(Decimal(0),session['energy_kwh'])*hold['ceiling_rate'])
        else:held=hold['held_jod']
        c.execute("UPDATE ev2.wallet_holds SET state='review',held_jod=greatest(held_jod,%s),updated_at=now() WHERE session_id=%s",(held,session['id']))

def recover_after_reboot(c,charger,boot_at,connector_id=None):
    """Close a superseded transaction using only its own persisted meter data.

    Called only when a new StartTransaction arrives on an outlet that still has
    an older active record. BootNotification alone is deliberately insufficient:
    server deploys and network reconnects can also trigger it. The new transaction
    always remains separate. If no usable energy delta exists, retain the hold
    for review rather than inventing kWh or releasing money silently.
    """
    sessions=c.execute("SELECT s.*,b.tariff_id,b.periods FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id WHERE s.charger_id=%s AND s.status='active' AND (%s IS NULL OR s.connector_id=%s) ORDER BY s.id FOR UPDATE OF s",(charger,connector_id,connector_id)).fetchall()
    recovered=[]
    for session in sessions:
        previous=c.execute('SELECT session_id FROM ev2.power_recoveries31 WHERE session_id=%s',(session['id'],)).fetchone()
        if previous:continue
        # Require a charger BootNotification after this transaction began. A new
        # transaction alone is not enough evidence: duplicate StartTransaction
        # messages must never close a healthy charging session.
        boot=c.execute("""SELECT received_at FROM ev2.events
          WHERE charger_id=%s AND action='BootNotification' AND received_at>=%s
          ORDER BY received_at DESC LIMIT 1""",(charger,session['started_at'])).fetchone()
        if not boot:continue
        boundary_at=boot['received_at']
        readings=c.execute("""SELECT sampled_at,energy_wh FROM ev2.meter_values
          WHERE charger_id=%s AND transaction_id=%s AND connector_id=%s AND energy_wh IS NOT NULL
            AND sampled_at>=%s AND sampled_at<=%s AND coalesce(sample->>'location','Outlet')='Outlet'
            AND NOT sample ? 'phase' AND coalesce(sample->>'format','Raw')='Raw'
          ORDER BY sampled_at,id""",(charger,session['id'],session['connector_id'],session['started_at'],boundary_at)).fetchall()
        good=[]
        for r in readings:
            try:
                value=Decimal(str(r['energy_wh']))
                if value.is_finite() and value>=0:good.append((r['sampled_at'],value))
            except Exception:pass
        # Only readings saved before reboot are evidence. Never use a later
        # transaction's register value, even if it is on the same connector.
        points=[(session['started_at'],Decimal(str(session['meter_start'])))]
        points.extend(good)
        has_saved_meter=bool(good)
        last_at,last_wh=points[-1]
        if has_saved_meter:
            energy,energy_error=final_energy(int(session['meter_start']),int(last_wh),session['started_at'].isoformat(),last_at.isoformat())
            stop_at=last_at;meter_stop=int(last_wh)
        else:
            # Do not present the transaction's initial register as a stop reading.
            energy,energy_error=None,'no_saved_meter_after_start'
            stop_at=boundary_at;meter_stop=None;last_at=None
        bill=None
        if has_saved_meter and session.get('periods') and energy is not None:
            from pricing import estimate_final
            bill=estimate_final(session['periods'],points,Decimal(str(last_wh))-Decimal(str(session['meter_start'])),'charger_reboot_without_stop')
            if bill.get('quality') in ('measured','estimated') and bill.get('amount_jod') is not None:
                energy=sum((Decimal(str(line['energy_kwh'])) for line in bill.get('lines',[])),Decimal(0)) if bill.get('lines') else energy
        review=(bill.get('reason') if bill else None) or energy_error or 'missing_stop_before_new_transaction'
        quality=bill.get('quality') if bill else 'needs_review'
        status='completed' if quality in ('measured','estimated') and bill.get('amount_jod') is not None else 'needs_review'
        c.execute("""UPDATE ev2.sessions SET meter_stop=%s,stopped_at=%s,energy_kwh=%s,status=%s,
          stop_reason='PowerLoss',review_reason=%s WHERE id=%s AND status='active'""",
          (meter_stop,stop_at,energy,status,None if status=='completed' else review,session['id']))
        if bill is not None:
            c.execute("INSERT INTO ev2.invoices(session_id,tariff_id,amount_jod,quality,breakdown) VALUES(%s,%s,%s,%s,%s) ON CONFLICT(session_id) DO NOTHING",
              (session['id'],session.get('tariff_id'),bill.get('amount_jod'),quality,Jsonb({**bill,'reason':'missing_stop_before_new_transaction','estimate_note':'تقدير مبني على قراءات الجلسة القديمة المحفوظة فقط؛ الجلسة الجديدة مستقلة ولا تُدمج معها.'})))
        c.execute('INSERT INTO ev2.power_recoveries31(session_id,charger_id,boundary_at,last_meter_at,meter_stop,quality,reason) VALUES(%s,%s,%s,%s,%s,%s,%s)',
          (session['id'],charger,boundary_at,last_at,meter_stop,quality,review))
        finish_session(c,{**session,'energy_kwh':energy},bill)
        c.execute("INSERT INTO ev2.audit(actor,action,entity,details) VALUES('system','power_loss_session_recovered',%s,%s)",
          (str(session['id']),Jsonb({'charger_id':charger,'connector_id':session['connector_id'],'boundary_at':boundary_at.isoformat(),'last_meter_at':last_at.isoformat() if last_at else None,'quality':quality,'reason':review})))
        recovered.append({'session_id':session['id'],'quality':quality,'energy_kwh':energy})
    return recovered

def watch(store,charger):
    with store.pool.connection() as c:
        c.execute('SELECT id FROM ev2.chargers WHERE id=%s FOR UPDATE',(charger,))
        sessions=c.execute("SELECT s.* FROM ev2.sessions s JOIN ev2.wallet_holds h ON h.session_id=s.id WHERE s.charger_id=%s AND s.status='active' AND h.state='active'",(charger,)).fetchall()
        for session in sessions:accrue(c,session)

def reconcile_estimated(store,limit=500):
    """Automatically settle old completed invoices that have enough data to estimate."""
    ids=store.query("""SELECT s.id FROM ev2.sessions s JOIN ev2.invoices i ON i.session_id=s.id
      JOIN ev2.wallet_holds h ON h.session_id=s.id JOIN ev2.billing_context b ON b.session_id=s.id
      WHERE s.status<>'active' AND i.quality='needs_review' AND i.amount_jod IS NULL
        AND h.state='review' AND b.periods IS NOT NULL AND b.periods<>'[]'::jsonb
        AND NOT EXISTS(SELECT 1 FROM ev2.billing_reviews r WHERE r.session_id=s.id)
      ORDER BY s.stopped_at NULLS LAST,s.id LIMIT %s""",(limit,))
    settled=0
    from pricing import estimate_final
    for candidate in ids:
        with store.pool.connection() as c:
            row=c.execute("""SELECT s.*,b.periods,b.tariff_id,i.quality,i.breakdown,h.state AS hold_state
              FROM ev2.sessions s JOIN ev2.billing_context b ON b.session_id=s.id
              JOIN ev2.invoices i ON i.session_id=s.id JOIN ev2.wallet_holds h ON h.session_id=s.id
              WHERE s.id=%s FOR UPDATE OF s,i,h""",(candidate['id'],)).fetchone()
            if not row or row['status']=='active' or row['hold_state']!='review' or row['quality']!='needs_review':continue
            if c.execute('SELECT session_id FROM ev2.billing_reviews WHERE session_id=%s',(row['id'],)).fetchone():continue
            readings=c.execute("""SELECT sampled_at,energy_wh FROM ev2.meter_values
              WHERE charger_id=%s AND transaction_id=%s AND connector_id=%s AND energy_wh IS NOT NULL
                AND sampled_at>=%s AND sampled_at<=%s
                AND coalesce(sample->>'location','Outlet')='Outlet' AND NOT sample ? 'phase'
                AND coalesce(sample->>'format','Raw')='Raw' ORDER BY sampled_at,id""",
              (row['charger_id'],row['id'],row['connector_id'],row['started_at'],row['stopped_at'])).fetchall()
            points=[(row['started_at'],row['meter_start'])]+[(r['sampled_at'],r['energy_wh']) for r in readings]
            if row['stopped_at'] is not None and row['meter_stop'] is not None:
                points.append((row['stopped_at'],row['meter_stop']))
            hint=None
            try:
                delta=Decimal(str(row['meter_stop']))-Decimal(str(row['meter_start']))
                if delta>=0:hint=delta
            except Exception:pass
            bill=estimate_final(row['periods'],points,hint,row['review_reason'])
            if bill['quality']!='estimated' or bill.get('amount_jod') is None:continue
            energy=row['energy_kwh']
            if energy is None:
                try:energy=sum((Decimal(str(line['energy_kwh'])) for line in bill.get('lines',[])),Decimal(0))
                except Exception:energy=None
            c.execute("UPDATE ev2.invoices SET amount_jod=%s,quality='estimated',breakdown=%s WHERE session_id=%s",
                      (bill['amount_jod'],Jsonb(bill),row['id']))
            c.execute("UPDATE ev2.sessions SET status='completed',energy_kwh=coalesce(energy_kwh,%s),review_reason=NULL WHERE id=%s",
                      (energy,row['id']))
            finish_session(c,{**row,'energy_kwh':energy},bill)
            c.execute("INSERT INTO ev2.audit(actor,action,entity,details) VALUES('system','automatic_estimated_settlement',%s,%s)",
                      (str(row['id']),Jsonb({'amount_jod':str(bill['amount_jod']),'reason':bill.get('estimate_reason') or bill.get('reason')})))
            settled+=1
    return settled

def credit(c,wallet_id,request_id,amount,actor,reference,collector_operator_id=None):
    wallet=wallet_row(c,wallet_id);amount=money(amount)
    if amount<=0:raise FundsError('أدخل مبلغًا موجبًا')
    if collector_operator_id is not None and wallet['kind']!='customer_prepaid':raise FundsError('يُسجل محصل النقد لمحافظ الزبائن فقط')
    previous=c.execute('SELECT * FROM ev2.wallet_ledger WHERE id=%s',(request_id,)).fetchone()
    if previous:
        if (previous['wallet_id']!=wallet_id or previous['kind']!='topup' or previous['amount_jod']!=amount
            or previous['reference']!=reference or previous.get('collector_operator_id')!=collector_operator_id):raise FundsError('معرّف العملية مستخدم لطلب مختلف')
        return previous
    if wallet.get('archived_at'):raise FundsError('استعد المحفظة المؤرشفة قبل إضافة رصيد')
    if wallet['balance_jod']+amount>Decimal('999999999999.999'):raise FundsError('الرصيد يتجاوز الحد المسموح')
    c.execute("INSERT INTO ev2.wallet_ledger(id,wallet_id,kind,amount_jod,actor,reference,collector_operator_id) VALUES(%s,%s,'topup',%s,%s,%s,%s)",(request_id,wallet_id,amount,actor,reference,collector_operator_id))
    c.execute('UPDATE ev2.wallets SET balance_jod=balance_jod+%s WHERE id=%s',(amount,wallet_id))
    return {'id':str(request_id),'amount_jod':amount,'kind':wallet['kind'],'collector_operator_id':collector_operator_id}

def deduct_customer_wallet(c,wallet_id,request_id,amount,actor,reason):
    wallet=wallet_row(c,wallet_id);amount=money(amount);reason=str(reason).strip()
    if wallet['kind']!='customer_prepaid':raise FundsError('الخصم متاح لمحفظة الزبون فقط')
    if amount<=0:raise FundsError('أدخل مبلغًا موجبًا')
    if len(reason)<5:raise FundsError('اكتب سبب الخصم (5 أحرف على الأقل)')
    previous=c.execute('SELECT * FROM ev2.wallet_ledger WHERE id=%s',(request_id,)).fetchone()
    if previous:
        if (previous['wallet_id']!=wallet_id or previous['kind']!='manual_deduction' or previous['amount_jod']!=amount or previous['reference']!=reason or previous['actor']!=actor):
            raise FundsError('معرّف العملية مستخدم لطلب خصم مختلف')
        return {'id':str(request_id),'amount_jod':amount,'balance_jod':wallet['balance_jod'],'replayed':True}
    if wallet.get('archived_at'):raise FundsError('استعد المحفظة المؤرشفة قبل الخصم')
    if amount>available(c,wallet):raise FundsError('الرصيد المتاح لا يكفي للخصم بعد احتساب حجوزات الشحن')
    c.execute("INSERT INTO ev2.wallet_ledger(id,wallet_id,kind,amount_jod,actor,reference) VALUES(%s,%s,'manual_deduction',%s,%s,%s)",(request_id,wallet_id,amount,actor,reason))
    balance=wallet['balance_jod']-amount
    c.execute('UPDATE ev2.wallets SET balance_jod=%s WHERE id=%s',(balance,wallet_id))
    return {'id':str(request_id),'amount_jod':amount,'balance_jod':balance,'replayed':False}

def topup_with_cashback(c,wallet_id,request_id,amount,actor,reference,collector_operator_id):
    wallet=wallet_row(c,wallet_id)
    if wallet['kind']=='customer_prepaid' and not collector_operator_id:raise FundsError('اختر الموظف الذي استلم النقد')
    result=credit(c,wallet_id,request_id,amount,actor,reference,collector_operator_id)
    bonus=Decimal('0.000')
    if wallet['kind']=='customer_prepaid':
        gift_reference='cashback:topup:'+str(request_id)
        reward=c.execute('SELECT cashback_jod FROM ev2.wallet_topup_rewards36 WHERE topup_id=%s FOR UPDATE',(request_id,)).fetchone()
        if reward:
            bonus=reward['cashback_jod']
        else:
            settings=c.execute('SELECT enabled,percent FROM ev2.wallet_cashback_settings36 WHERE id=1 FOR UPDATE').fetchone()
            percent=settings['percent'] if settings and settings['enabled'] else Decimal('0.00')
            bonus=rounded(money(amount)*percent/Decimal(100)) if percent>0 else Decimal('0.000')
            if bonus>0:
                if wallet['balance_jod']+money(amount)+bonus>Decimal('999999999999.999'):raise FundsError('الرصيد بعد الكاش باك يتجاوز الحد المسموح')
                c.execute("INSERT INTO ev2.wallet_ledger(id,wallet_id,kind,amount_jod,actor,reference) VALUES(%s,%s,'cashback',%s,%s,%s)",(uuid4(),wallet_id,bonus,actor,gift_reference))
                c.execute('UPDATE ev2.wallets SET balance_jod=balance_jod+%s WHERE id=%s',(bonus,wallet_id))
            c.execute('INSERT INTO ev2.wallet_topup_rewards36(topup_id,cashback_percent,cashback_jod) VALUES(%s,%s,%s)',(request_id,percent,bonus))
    result={**result,'cashback_jod':bonus,'credited_total_jod':money(amount)+bonus}
    return result


def operator_due(c,operator_id):
    charges=c.execute("SELECT coalesce(sum(l.amount_jod),0) AS amount FROM ev2.wallet_ledger l JOIN ev2.wallets w ON w.id=l.wallet_id WHERE w.operator_id=%s AND w.kind='employee_credit' AND l.kind='charge'",(operator_id,)).fetchone()['amount']
    topups=c.execute("SELECT coalesce(sum(l.amount_jod),0) AS amount FROM ev2.wallet_ledger l JOIN ev2.wallets w ON w.id=l.wallet_id WHERE l.collector_operator_id=%s AND l.kind='topup' AND w.kind='customer_prepaid'",(operator_id,)).fetchone()['amount']
    paid=c.execute('SELECT coalesce(sum(h.amount_jod),0) AS amount FROM ev2.handovers h WHERE h.operator_id=%s AND NOT EXISTS(SELECT 1 FROM ev2.handover_reversals r WHERE r.handover_id=h.id)',(operator_id,)).fetchone()['amount']
    return charges+topups-paid

def handover(c,operator_id,request_id,amount,actor,reference):
    if not c.execute('SELECT id FROM ev2.operators WHERE id=%s FOR UPDATE',(operator_id,)).fetchone():raise FundsError('الموظف غير موجود')
    # Serialise handovers with any concurrent final charges through all employee wallets.
    c.execute("SELECT id FROM ev2.wallets WHERE operator_id=%s ORDER BY id FOR UPDATE",(operator_id,)).fetchall()
    amount=money(amount)
    previous=c.execute('SELECT * FROM ev2.handovers WHERE id=%s',(request_id,)).fetchone()
    if previous:
        if previous['operator_id']!=operator_id or previous['amount_jod']!=amount or previous['reference']!=reference:raise FundsError('معرّف التسليم مستخدم لطلب مختلف')
        return previous
    if amount<=0 or amount>operator_due(c,operator_id):raise FundsError('المبلغ أكبر من المطلوب تسليمه أو غير موجب')
    c.execute('INSERT INTO ev2.handovers(id,operator_id,amount_jod,actor,reference) VALUES(%s,%s,%s,%s,%s)',(request_id,operator_id,amount,actor,reference))
    return {'id':str(request_id),'remaining_due_jod':operator_due(c,operator_id)}
