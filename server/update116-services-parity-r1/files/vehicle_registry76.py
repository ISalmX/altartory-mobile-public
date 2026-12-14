"""Central, searchable vehicle inventory joining customer cars and MAC VINs."""
from fastapi import APIRouter, Depends, HTTPException, Query
from admin_api import require_write, audit
from operations import lock

VIN_PATTERN = r'^[A-HJ-NPR-Z0-9]{17}$'


def vehicle_identifier115(value):
    import re
    value = str(value or '').strip().upper()
    if re.fullmatch(VIN_PATTERN, value):
        return value
    if re.fullmatch(r'[0-9A-F]{12}', value) or re.fullmatch(r'[0-9A-F]{2}([.:-])[0-9A-F]{2}(?:\1[0-9A-F]{2}){4}', value) or re.fullmatch(r'[0-9A-F]{4}(?:\.[0-9A-F]{4}){2}', value):
        return value
    raise HTTPException(422, 'أدخل شصيًا من 17 خانة أو MAC صحيحًا مثل 90.12.A1.70.05.9F')


def identifier_key115(value):
    import re
    return re.sub(r'[:.-]', '', vehicle_identifier115(value))



def attach_vehicle_registry76(app, admin_auth):
    router = APIRouter(dependencies=[Depends(admin_auth)])

    @router.get('/api/vehicle-registry')
    def vehicle_registry(q: str = Query(default='', max_length=100), include_archived: bool = False):
        term = '%' + q.strip() + '%'
        return app.state.store.query("""WITH known_vins AS (
          SELECT vin FROM ev2.mac_vehicle_registry
          UNION SELECT id_tag FROM ev2.cards WHERE id_tag ~ '^[A-HJ-NPR-Z0-9]{17}$' OR upper(id_tag) ~ '^([0-9A-F]{12}|([0-9A-F]{2}[.:-]){5}[0-9A-F]{2}|[0-9A-F]{4}([.][0-9A-F]{4}){2})$'
          UNION SELECT id_tag FROM ev2.sessions WHERE id_tag ~ '^[A-HJ-NPR-Z0-9]{17}$' OR upper(id_tag) ~ '^([0-9A-F]{12}|([0-9A-F]{2}[.:-]){5}[0-9A-F]{2}|[0-9A-F]{4}([.][0-9A-F]{4}){2})$'
        ), inventory AS (
          SELECT 'vehicle'::text AS record_type, 'V:'||v.id::text AS record_id,
            v.id AS vehicle_id, mv.vin AS chassis_number, v.mac_address115 AS mac_address, v.plate_number,
            coalesce(nullif(v.plate_code,''),substring(v.plate_number FROM '^([0-9]{1,3})[-–]'),'') AS plate_code,
            coalesce(nullif(v.plate_digits,''),substring(v.plate_number FROM '[-–]([0-9]{1,6})$'),v.plate_number) AS plate_digits,
            v.vehicle_type,
            v.customer_id, c.full_name AS customer_name, c.phone AS customer_phone,
            c.status AS account_status, w.id AS wallet_id, f.id AS fleet_id, f.name AS fleet_name,
            coalesce(driver.full_name,'') AS driver_name, v.archived_at,
            (SELECT count(*) FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id
              WHERE b.vehicle_id=v.id OR s.id_tag=v.mac_address115 OR EXISTS(SELECT 1 FROM ev2.mac_vehicle_registry history115 WHERE history115.vehicle_id=v.id AND history115.vin=s.id_tag)) AS sessions,
            (SELECT max(s.started_at) FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id
              WHERE b.vehicle_id=v.id OR s.id_tag=v.mac_address115 OR EXISTS(SELECT 1 FROM ev2.mac_vehicle_registry history115 WHERE history115.vehicle_id=v.id AND history115.vin=s.id_tag)) AS last_session
          FROM ev2.vehicles v
          JOIN ev2.customers c ON c.id=v.customer_id
          LEFT JOIN ev2.wallets w ON w.customer_id=c.id AND w.kind='customer_prepaid' AND w.archived_at IS NULL
          LEFT JOIN ev2.mac_vehicle_registry mv ON mv.vehicle_id=v.id AND mv.archived_at IS NULL
          LEFT JOIN ev2.fleet_vehicles fv ON fv.vehicle_id=v.id AND fv.active
          LEFT JOIN ev2.fleet_companies f ON f.id=fv.company_id
          LEFT JOIN ev2.fleet_vehicle_assignments fa ON fa.vehicle_id=v.id AND fa.ends_at IS NULL
          LEFT JOIN ev2.customers driver ON driver.id=fa.customer_id
          WHERE (%s OR v.archived_at IS NULL)
          UNION ALL
          SELECT 'mac'::text AS record_type, 'M:'||k.vin AS record_id,
            r.vehicle_id, k.vin AS chassis_number, v.mac_address115 AS mac_address, coalesce(r.plate_number,'') AS plate_number,
            coalesce(nullif(v.plate_code,''),substring(coalesce(r.plate_number,'') FROM '^([0-9]{1,3})[-–]'),'') AS plate_code,
            coalesce(nullif(v.plate_digits,''),substring(coalesce(r.plate_number,'') FROM '[-–]([0-9]{1,6})$'),coalesce(r.plate_number,'')) AS plate_digits,
            coalesce(v.vehicle_type,'') AS vehicle_type, c.id AS customer_id, c.full_name AS customer_name,
            c.phone AS customer_phone, c.status AS account_status, w.id AS wallet_id,
            f.id AS fleet_id, f.name AS fleet_name, coalesce(driver.full_name,'') AS driver_name,
            r.archived_at,
            (SELECT count(*) FROM ev2.sessions s WHERE s.id_tag=k.vin) AS sessions,
            (SELECT max(s.started_at) FROM ev2.sessions s WHERE s.id_tag=k.vin) AS last_session
          FROM known_vins k
          LEFT JOIN ev2.mac_vehicle_registry r ON r.vin=k.vin
          LEFT JOIN ev2.vehicles v ON v.id=r.vehicle_id
          LEFT JOIN ev2.wallets w ON w.id=coalesce(r.wallet_id,
            (SELECT cw.id FROM ev2.cards card JOIN ev2.wallets cw ON cw.id=card.wallet_id AND cw.kind='customer_prepaid'
             WHERE card.id_tag=k.vin ORDER BY cw.id LIMIT 1))
          LEFT JOIN LATERAL (SELECT b.customer_id FROM ev2.sessions s JOIN ev2.billing_context b ON b.session_id=s.id
            WHERE s.id_tag=k.vin AND b.customer_id IS NOT NULL ORDER BY s.started_at DESC LIMIT 1) prior ON true
          LEFT JOIN ev2.customers c ON c.id=coalesce(v.customer_id,w.customer_id,prior.customer_id)
          LEFT JOIN ev2.fleet_vehicles fv ON fv.vehicle_id=coalesce(r.vehicle_id,v.id) AND fv.active
          LEFT JOIN ev2.fleet_companies f ON f.id=fv.company_id
          LEFT JOIN ev2.fleet_vehicle_assignments fa ON fa.vehicle_id=coalesce(r.vehicle_id,v.id) AND fa.ends_at IS NULL
          LEFT JOIN ev2.customers driver ON driver.id=fa.customer_id
          WHERE r.vehicle_id IS NULL AND NOT EXISTS(SELECT 1 FROM ev2.vehicles owned115 WHERE owned115.mac_address115=k.vin) AND (%s OR r.archived_at IS NULL)
        )
        SELECT *, (archived_at IS NOT NULL) AS archived FROM inventory
        WHERE (%s='' OR coalesce(chassis_number,'')||' '||coalesce(mac_address,'') ILIKE %s OR plate_number ILIKE %s OR vehicle_type ILIKE %s
          OR customer_name ILIKE %s OR customer_phone ILIKE %s OR fleet_name ILIKE %s OR driver_name ILIKE %s)
        ORDER BY archived, customer_name NULLS LAST, plate_number, chassis_number""",
          (include_archived, include_archived, q.strip(), term, term, term, term, term, term, term))

    @router.get('/api/vehicle-registry/customers')
    def vehicle_registry_customers(q: str = Query(default='', max_length=100)):
        term = '%' + q.strip() + '%'
        return app.state.store.query("""SELECT c.id,c.full_name,c.phone,c.status,w.id AS wallet_id
          FROM ev2.customers c LEFT JOIN ev2.wallets w ON w.customer_id=c.id
            AND w.kind='customer_prepaid' AND w.archived_at IS NULL
          WHERE c.archived_at IS NULL AND c.status='approved'
            AND (%s='' OR c.full_name ILIKE %s OR c.phone ILIKE %s)
          ORDER BY c.full_name,c.id LIMIT 500""", (q.strip(), term, term))

    def validate_fields(data):
        import re
        digits_map = str.maketrans('٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789')
        code = str(data.get('plate_code', '') or '').strip().translate(digits_map)
        digits = str(data.get('plate_digits', data.get('plate_number', '')) or '').strip().translate(digits_map)
        combined = re.fullmatch(r'\s*(\d{1,3})\s*[-–]\s*(\d{1,6})\s*', digits)
        if combined:
            code, digits = code or combined.group(1), combined.group(2)
        plate = (code + '-' if code else '') + digits
        vehicle_type = str(data.get('vehicle_type', '')).strip()
        try:
            customer_id = int(data.get('customer_id')) if data.get('customer_id') not in (None, '') else None
        except (TypeError, ValueError):
            raise HTTPException(422, 'اختر حسابًا صحيحًا')
        if code and not re.fullmatch(r'\d{1,3}', code):
            raise HTTPException(422, 'ترميز السيارة يجب أن يكون من خانة إلى 3 خانات')
        if not re.fullmatch(r'\d{1,6}', digits) or len(plate) < 2:
            raise HTTPException(422, 'أدخل ترميز السيارة ورقمها بشكل صحيح')
        if not 2 <= len(vehicle_type) <= 100:
            raise HTTPException(422, 'أدخل نوع السيارة أو موديلها')
        if customer_id is None:
            raise HTTPException(422, 'اختر حساب الزبون المرتبط بالسيارة')
        return code, digits, plate, vehicle_type, customer_id

    def save_mac(c, vin, code, digits, plate, vehicle_type, customer_id, actor, allow_transfer=False, preferred_vehicle_id=None):
        vin = vehicle_identifier115(vin)
        equivalent = c.execute("SELECT vin FROM ev2.mac_vehicle_registry WHERE upper(regexp_replace(vin,'[:.-]','','g'))=%s AND vin<>%s AND (%s=0 OR vehicle_id IS DISTINCT FROM %s OR archived_at IS NULL) LIMIT 1", (identifier_key115(vin),vin,preferred_vehicle_id or 0,preferred_vehicle_id or 0)).fetchone()
        if equivalent:
            raise HTTPException(409, 'هذا المعرّف موجود بصيغة أخرى: ' + equivalent['vin'])
        customer = c.execute("""SELECT c.id,w.id AS wallet_id FROM ev2.customers c
          JOIN ev2.wallets w ON w.customer_id=c.id AND w.kind='customer_prepaid' AND w.archived_at IS NULL
          WHERE c.id=%s AND c.status='approved' AND c.archived_at IS NULL FOR UPDATE OF c,w""", (customer_id,)).fetchone()
        if not customer:
            raise HTTPException(422, 'الحساب غير مفعل أو لا يملك محفظة زبون فعالة')
        old = c.execute('SELECT * FROM ev2.mac_vehicle_registry WHERE vin=%s FOR UPDATE', (vin,)).fetchone()
        if old and old.get('retired_at115') is not None and preferred_vehicle_id is None:
            raise HTTPException(409, 'هذا معرّف سابق؛ استخدم تعديل الشاصي / MAC من سجل السيارة')
        if c.execute("SELECT id FROM ev2.sessions WHERE id_tag=%s AND status='active'", (vin,)).fetchone():
            raise HTTPException(409, 'لا يمكن نقل أو تعديل سيارة أثناء وجود جلسة شحن نشطة')
        # A chassis number is also the OCPP idTag used by MAC chargers. Create or
        # bind that tag as a customer card in the same transaction as the vehicle.
        card = c.execute('SELECT wallet_id,operator_id,archived_at FROM ev2.cards WHERE id_tag=%s FOR UPDATE', (vin,)).fetchone()
        card_created = card is None
        if card:
            if card['archived_at'] is not None:
                raise HTTPException(409, 'بطاقة رقم الشاصي مؤرشفة؛ استعدها من إدارة البطاقات أولًا')
            if card['operator_id'] is not None:
                raise HTTPException(409, 'رقم الشاصي مسجل كبطاقة موظف؛ راجع إدارة البطاقات قبل ربطه بالزبون')
            if card['wallet_id'] is not None and card['wallet_id'] != customer['wallet_id']:
                can_transfer = allow_transfer and old and old['wallet_id'] == card['wallet_id']
                if not can_transfer:
                    raise HTTPException(409, 'رقم الشاصي مرتبط بمحفظة زبون أخرى؛ استخدم تعديل / نقل السيارة لنقلها صراحةً')
                c.execute('UPDATE ev2.cards SET wallet_id=%s WHERE id_tag=%s', (customer['wallet_id'], vin))
            elif card['wallet_id'] is None:
                c.execute('UPDATE ev2.cards SET wallet_id=%s WHERE id_tag=%s', (customer['wallet_id'], vin))
        else:
            c.execute("INSERT INTO ev2.cards(id_tag,label,wallet_id,active) VALUES(%s,%s,%s,true)",
                      (vin, 'سيارة ' + plate, customer['wallet_id']))
        if preferred_vehicle_id is not None and old and old['vehicle_id'] not in (None, preferred_vehicle_id):
            raise HTTPException(409, 'المعرّف مرتبط بسيارة أخرى؛ لا يمكن نقله بهذه العملية')
        vehicle_id = preferred_vehicle_id if preferred_vehicle_id is not None else (old['vehicle_id'] if old else None)
        if vehicle_id:
            if c.execute('SELECT 1 FROM ev2.fleet_vehicles WHERE vehicle_id=%s AND active', (vehicle_id,)).fetchone():
                current = c.execute('SELECT customer_id,plate_number FROM ev2.vehicles WHERE id=%s FOR UPDATE', (vehicle_id,)).fetchone()
                if current and (current['customer_id'] != customer_id or current['plate_number'].strip().lower() != plate.lower()):
                    raise HTTPException(409, 'أخرج السيارة من الأسطول أولًا قبل تغيير حسابها أو رقمها')
        else:
            matching = c.execute('SELECT id FROM ev2.vehicles WHERE customer_id=%s AND lower(btrim(plate_number))=lower(btrim(%s)) ORDER BY archived_at NULLS FIRST,id FOR UPDATE LIMIT 1', (customer_id, plate)).fetchone()
            if matching:
                vehicle_id = matching['id']
            else:
                row = c.execute('INSERT INTO ev2.vehicles(customer_id,plate_number,plate_code,plate_digits,vehicle_type) VALUES(%s,%s,%s,%s,%s) RETURNING id', (customer_id, plate, code, digits, vehicle_type)).fetchone()
                vehicle_id = row['id']
        if vehicle_id:
            duplicate = c.execute('SELECT id FROM ev2.vehicles WHERE customer_id=%s AND lower(btrim(plate_number))=lower(btrim(%s)) AND id<>%s AND archived_at IS NULL', (customer_id, plate, vehicle_id)).fetchone()
            if duplicate:
                raise HTTPException(409, 'يوجد رقم السيارة نفسه في حساب الزبون')
            c.execute('UPDATE ev2.vehicles SET customer_id=%s,plate_number=%s,plate_code=%s,plate_digits=%s,vehicle_type=%s,archived_at=NULL WHERE id=%s', (customer_id, plate, code, digits, vehicle_type, vehicle_id))
        row = c.execute("""INSERT INTO ev2.mac_vehicle_registry(vin,plate_number,wallet_id,vehicle_id,archived_at,updated_at,updated_by)
          VALUES(%s,%s,%s,%s,NULL,now(),%s)
          ON CONFLICT(vin) DO UPDATE SET plate_number=excluded.plate_number,wallet_id=excluded.wallet_id,
            vehicle_id=excluded.vehicle_id,archived_at=NULL,retired_at115=NULL,updated_at=now(),updated_by=excluded.updated_by
          RETURNING vin,plate_number,wallet_id,vehicle_id""", (vin, plate, customer['wallet_id'], vehicle_id, actor)).fetchone()
        audit(c, actor, 'vehicle_registry_mac_saved', vin, {'plate_number': plate, 'plate_code': code, 'plate_digits': digits, 'customer_id': customer_id, 'vehicle_id': vehicle_id, 'card_created': card_created})
        result = dict(row)
        result['card_created'] = card_created
        return result

    @router.post('/api/vehicle-registry/mac', dependencies=[Depends(require_write)])
    def add_mac_vehicle(data: dict, actor=Depends(admin_auth)):
        code, digits, plate, vehicle_type, customer_id = validate_fields(data)
        vin = str(data.get('chassis_number', '')).strip().upper()
        with app.state.store.pool.connection() as c:
            lock(c)
            return save_mac(c, vin, code, digits, plate, vehicle_type, customer_id, actor)

    @router.put('/api/vehicle-registry/mac/{vin}', dependencies=[Depends(require_write)])
    def update_mac_vehicle(vin: str, data: dict, actor=Depends(admin_auth)):
        code, digits, plate, vehicle_type, customer_id = validate_fields(data)
        with app.state.store.pool.connection() as c:
            lock(c)
            return save_mac(c, vin, code, digits, plate, vehicle_type, customer_id, actor, allow_transfer=True)

    @router.put('/api/vehicle-registry/vehicles/{vehicle_id}/mac', dependencies=[Depends(require_write)])
    def set_vehicle_mac115(vehicle_id: int, data: dict, actor=Depends(admin_auth)):
        import re
        mac = vehicle_identifier115(data.get('mac_address'))
        if re.fullmatch(VIN_PATTERN,mac):
            raise HTTPException(422,'هذه الخانة لعنوان MAC وليست رقم الشصي')
        if data.get('confirmed') is not True:
            raise HTTPException(422,'أكد ربط بطاقة MAC بحساب صاحب السيارة')
        with app.state.store.pool.connection() as c:
            lock(c)
            vehicle = c.execute('SELECT * FROM ev2.vehicles WHERE id=%s AND archived_at IS NULL FOR UPDATE',(vehicle_id,)).fetchone()
            if not vehicle:
                raise HTTPException(404,'السيارة غير موجودة أو مؤرشفة')
            old = vehicle.get('mac_address115') or ''
            if str(data.get('expected_mac','') or '') != old:
                raise HTTPException(409,'تغيّر MAC؛ حدّث الصفحة قبل الحفظ')
            if c.execute("SELECT 1 FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id WHERE s.status='active' AND (b.vehicle_id=%s OR upper(regexp_replace(s.id_tag,'[:.-]','','g')) IN (%s,%s)) LIMIT 1",(vehicle_id,identifier_key115(old) if old else '',identifier_key115(mac))).fetchone():
                raise HTTPException(409,'أوقف جلسة السيارة النشطة قبل تعديل MAC')
            owner = c.execute("SELECT w.id FROM ev2.wallets w JOIN ev2.customers c ON c.id=w.customer_id WHERE c.id=%s AND c.status='approved' AND c.archived_at IS NULL AND w.kind='customer_prepaid' AND w.archived_at IS NULL FOR UPDATE OF c,w",(vehicle['customer_id'],)).fetchone()
            if not owner:
                raise HTTPException(422,'الحساب غير مفعل أو لا يملك محفظة زبون فعالة')
            if c.execute("SELECT id FROM ev2.vehicles WHERE id<>%s AND mac_address115 IS NOT NULL AND upper(regexp_replace(mac_address115,'[:.-]','','g'))=%s LIMIT 1",(vehicle_id,identifier_key115(mac))).fetchone():
                raise HTTPException(409,'عنوان MAC مربوط بسيارة أخرى')
            for tag in {old,mac} - {''}:
                card = c.execute('SELECT wallet_id,operator_id,archived_at FROM ev2.cards WHERE id_tag=%s FOR UPDATE',(tag,)).fetchone()
                if card and (card['operator_id'] is not None or card['wallet_id'] not in (None,owner['id']) or card['archived_at'] is not None):
                    raise HTTPException(409,'بطاقة هذا المعرّف مرتبطة بحساب آخر أو موظف أو مؤرشفة')
            other_format = c.execute("SELECT id_tag FROM ev2.cards WHERE upper(regexp_replace(id_tag,'[:.-]','','g'))=%s AND id_tag<>%s AND id_tag<>%s LIMIT 1",(identifier_key115(mac),mac,old)).fetchone()
            if other_format:
                raise HTTPException(409,'بطاقة MAC موجودة بصيغة أخرى؛ راجعها قبل إنشاء بطاقة جديدة')
            card = c.execute('SELECT id_tag,active,wallet_id FROM ev2.cards WHERE id_tag=%s FOR UPDATE',(mac,)).fetchone()
            created = not bool(card)
            if created:
                c.execute('INSERT INTO ev2.cards(id_tag,label,wallet_id,active) VALUES(%s,%s,%s,true)',(mac,mac,owner['id']))
            elif card['wallet_id'] is None:
                c.execute('UPDATE ev2.cards SET wallet_id=%s WHERE id_tag=%s',(owner['id'],mac))
            if old and old!=mac:
                c.execute('UPDATE ev2.cards SET active=false WHERE id_tag=%s AND wallet_id=%s AND operator_id IS NULL',(old,owner['id']))
            c.execute('UPDATE ev2.vehicles SET mac_address115=%s WHERE id=%s',(mac,vehicle_id))
            audit(c,actor,'vehicle_mac_card_linked115',str(vehicle_id),{'mac_address':mac,'wallet_id':owner['id'],'card_created':created})
            return {'ok':True,'vehicle_id':vehicle_id,'mac_address':mac,'wallet_id':owner['id'],'card_created':created,'active':True if created else bool(card['active'])}

    @router.put('/api/vehicle-registry/vehicles/{vehicle_id}/identifier', dependencies=[Depends(require_write)])
    def edit_vehicle_identifier115(vehicle_id: int, data: dict, actor=Depends(admin_auth)):
        new_identifier = vehicle_identifier115(data.get('chassis_number'))
        expected = str(data.get('expected_identifier', '') or '')
        if data.get('confirmed') is not True:
            raise HTTPException(422, 'أكد تعديل معرّف السيارة قبل الحفظ')
        with app.state.store.pool.connection() as c:
            lock(c)
            vehicle = c.execute('SELECT * FROM ev2.vehicles WHERE id=%s AND archived_at IS NULL FOR UPDATE', (vehicle_id,)).fetchone()
            if not vehicle:
                raise HTTPException(404, 'السيارة غير موجودة أو مؤرشفة')
            current = c.execute('SELECT * FROM ev2.mac_vehicle_registry WHERE vehicle_id=%s AND archived_at IS NULL FOR UPDATE', (vehicle_id,)).fetchone()
            old_identifier = current['vin'] if current else ''
            if expected != old_identifier:
                raise HTTPException(409, 'تغيّر المعرّف منذ فتح الصفحة؛ حدّث السجل وأعد المحاولة')
            if c.execute("SELECT 1 FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id WHERE s.status='active' AND (b.vehicle_id=%s OR upper(regexp_replace(s.id_tag,'[:.-]','','g')) IN (%s,%s)) LIMIT 1", (vehicle_id,identifier_key115(old_identifier) if old_identifier else '',identifier_key115(new_identifier))).fetchone():
                raise HTTPException(409, 'أوقف جلسة السيارة النشطة قبل تعديل الشصي أو MAC')
            owner_wallet = c.execute("SELECT id FROM ev2.wallets WHERE customer_id=%s AND kind='customer_prepaid' AND archived_at IS NULL FOR UPDATE", (vehicle['customer_id'],)).fetchone()
            if not owner_wallet:
                raise HTTPException(422, 'حساب السيارة لا يملك محفظة زبون فعالة')
            if current:
                old_card = c.execute('SELECT wallet_id,operator_id FROM ev2.cards WHERE id_tag=%s FOR UPDATE', (old_identifier,)).fetchone()
                if old_card and (old_card['operator_id'] is not None or old_card['wallet_id'] != owner_wallet['id']):
                    raise HTTPException(409, 'ربط البطاقة القديمة مختلف عن حساب السيارة؛ راجع ربط المحفظة أولًا')
            target = c.execute('SELECT * FROM ev2.mac_vehicle_registry WHERE vin=%s FOR UPDATE', (new_identifier,)).fetchone()
            if target and (target['vehicle_id'] not in (None, vehicle_id) or target['wallet_id'] not in (None, owner_wallet['id'])):
                raise HTTPException(409, 'المعرّف مستخدم لسيارة أو محفظة أخرى')
            code, digits = vehicle.get('plate_code') or '', vehicle.get('plate_digits') or ''
            plate, model, customer_id = vehicle['plate_number'], vehicle['vehicle_type'], vehicle['customer_id']
            if current and old_identifier != new_identifier:
                # Retain the original row for historical joins and disable only
                # this vehicle's former credential; no session or ledger rewrites.
                c.execute('UPDATE ev2.mac_vehicle_registry SET archived_at=now(),retired_at115=now(),updated_at=now(),updated_by=%s WHERE vin=%s', (actor,old_identifier))
                c.execute('UPDATE ev2.cards SET active=false WHERE id_tag=%s AND wallet_id=%s AND operator_id IS NULL', (old_identifier,current['wallet_id']))
            result = save_mac(c,new_identifier,code,digits,plate,model,customer_id,actor,preferred_vehicle_id=vehicle_id)
            audit(c,actor,'vehicle_identifier_changed115',str(vehicle_id),{'old_identifier':old_identifier,'new_identifier':new_identifier})
            return {**result,'previous_identifier':old_identifier,'exact_charger_tag_required':True}

    @router.put('/api/vehicle-registry/vehicles/{vehicle_id}', dependencies=[Depends(require_write)])
    def update_vehicle(vehicle_id: int, data: dict, actor=Depends(admin_auth)):
        code, digits, plate, vehicle_type, customer_id = validate_fields(data)
        with app.state.store.pool.connection() as c:
            lock(c)
            row = c.execute('SELECT * FROM ev2.vehicles WHERE id=%s FOR UPDATE', (vehicle_id,)).fetchone()
            if not row or row['archived_at'] is not None:
                raise HTTPException(404, 'السيارة غير موجودة أو مؤرشفة')
            target = c.execute("SELECT id FROM ev2.customers WHERE id=%s AND status='approved' AND archived_at IS NULL FOR UPDATE", (customer_id,)).fetchone()
            if not target:
                raise HTTPException(422, 'اختر حساب زبون مفعّلًا')
            if c.execute('SELECT id FROM ev2.sessions s JOIN ev2.billing_context b ON b.session_id=s.id WHERE b.vehicle_id=%s AND s.status=\'active\'', (vehicle_id,)).fetchone():
                raise HTTPException(409, 'أوقف جلسة الشحن قبل نقل السيارة أو تعديلها')
            if row.get('mac_address115') and c.execute("SELECT 1 FROM ev2.sessions WHERE id_tag=%s AND status='active'", (row['mac_address115'],)).fetchone():
                raise HTTPException(409, 'أوقف جلسة MAC النشطة قبل نقل السيارة أو تعديلها')
            if row.get('mac_address115') and row['customer_id'] != customer_id:
                old_card = c.execute('SELECT c.wallet_id,c.operator_id,w.customer_id FROM ev2.cards c LEFT JOIN ev2.wallets w ON w.id=c.wallet_id WHERE c.id_tag=%s FOR UPDATE OF c', (row['mac_address115'],)).fetchone()
                target_wallet = c.execute("SELECT id FROM ev2.wallets WHERE customer_id=%s AND kind='customer_prepaid' AND archived_at IS NULL FOR UPDATE", (customer_id,)).fetchone()
                if not old_card or old_card['operator_id'] is not None or old_card['customer_id'] != row['customer_id'] or not target_wallet:
                    raise HTTPException(409, 'راجع ربط بطاقة MAC بالمحفظة قبل نقل السيارة')
                c.execute('UPDATE ev2.cards SET wallet_id=%s WHERE id_tag=%s', (target_wallet['id'],row['mac_address115']))
            is_fleet = c.execute('SELECT 1 FROM ev2.fleet_vehicles WHERE vehicle_id=%s AND active', (vehicle_id,)).fetchone()
            if is_fleet and row['customer_id'] != customer_id:
                raise HTTPException(409, 'أخرج السيارة من الأسطول أولًا قبل نقل ملكيتها')
            duplicate = c.execute('SELECT id FROM ev2.vehicles WHERE customer_id=%s AND lower(btrim(plate_number))=lower(btrim(%s)) AND id<>%s AND archived_at IS NULL', (customer_id, plate, vehicle_id)).fetchone()
            if duplicate:
                raise HTTPException(409, 'رقم السيارة مسجل مسبقًا على هذا الحساب')
            c.execute('UPDATE ev2.vehicles SET customer_id=%s,plate_number=%s,plate_code=%s,plate_digits=%s,vehicle_type=%s WHERE id=%s', (customer_id, plate, code, digits, vehicle_type, vehicle_id))
            vin = c.execute('SELECT vin FROM ev2.mac_vehicle_registry WHERE vehicle_id=%s AND archived_at IS NULL FOR UPDATE', (vehicle_id,)).fetchone()
            if vin:
                wallet = c.execute("SELECT id FROM ev2.wallets WHERE customer_id=%s AND kind='customer_prepaid' AND archived_at IS NULL ORDER BY id LIMIT 1", (customer_id,)).fetchone()
                c.execute('UPDATE ev2.mac_vehicle_registry SET plate_number=%s,wallet_id=%s,updated_at=now(),updated_by=%s WHERE vin=%s', (plate, wallet['id'] if wallet else None, actor, vin['vin']))
            audit(c, actor, 'vehicle_registry_vehicle_updated', str(vehicle_id), {'plate_number': plate, 'plate_code': code, 'plate_digits': digits, 'vehicle_type': vehicle_type, 'customer_id': customer_id})
            return {'ok': True, 'vehicle_id': vehicle_id}

    @router.post('/api/vehicle-registry/vehicles/{vehicle_id}/archive', dependencies=[Depends(require_write)])
    def archive_vehicle(vehicle_id: int, actor=Depends(admin_auth)):
        with app.state.store.pool.connection() as c:
            lock(c)
            row = c.execute('SELECT id FROM ev2.vehicles WHERE id=%s AND archived_at IS NULL FOR UPDATE', (vehicle_id,)).fetchone()
            if not row:
                raise HTTPException(404, 'السيارة غير موجودة أو مؤرشفة')
            if c.execute("SELECT 1 FROM ev2.sessions s JOIN ev2.billing_context b ON b.session_id=s.id WHERE b.vehicle_id=%s AND s.status='active'", (vehicle_id,)).fetchone():
                raise HTTPException(409, 'أوقف جلسة الشحن قبل أرشفة السيارة')
            if c.execute('SELECT 1 FROM ev2.fleet_vehicles WHERE vehicle_id=%s AND active', (vehicle_id,)).fetchone():
                raise HTTPException(409, 'أخرج السيارة من الأسطول قبل أرشفتها')
            vins = c.execute('UPDATE ev2.mac_vehicle_registry SET archived_at=now(),updated_at=now(),updated_by=%s WHERE vehicle_id=%s AND archived_at IS NULL RETURNING vin', (actor, vehicle_id)).fetchall()
            c.execute('UPDATE ev2.vehicles SET archived_at=now() WHERE id=%s', (vehicle_id,))
            audit(c, actor, 'vehicle_registry_vehicle_archived', str(vehicle_id), {'vins': [x['vin'] for x in vins]})
            return {'ok': True}

    @router.post('/api/vehicle-registry/vehicles/{vehicle_id}/restore', dependencies=[Depends(require_write)])
    def restore_vehicle(vehicle_id: int, actor=Depends(admin_auth)):
        with app.state.store.pool.connection() as c:
            lock(c)
            row = c.execute('UPDATE ev2.vehicles SET archived_at=NULL WHERE id=%s AND archived_at IS NOT NULL RETURNING id', (vehicle_id,)).fetchone()
            if not row:
                raise HTTPException(404, 'السيارة غير موجودة أو مفعّلة')
            c.execute('UPDATE ev2.mac_vehicle_registry SET archived_at=NULL,updated_at=now(),updated_by=%s WHERE vehicle_id=%s AND retired_at115 IS NULL', (actor, vehicle_id))
            audit(c, actor, 'vehicle_registry_vehicle_restored', str(vehicle_id), {})
            return {'ok': True}

    @router.post('/api/vehicle-registry/mac/{vin}/archive', dependencies=[Depends(require_write)])
    def archive_mac_vehicle(vin: str, actor=Depends(admin_auth)):
        vin = vin.strip().upper()
        with app.state.store.pool.connection() as c:
            lock(c)
            if c.execute("SELECT id FROM ev2.sessions WHERE id_tag=%s AND status='active'", (vin,)).fetchone():
                raise HTTPException(409, 'أوقف جلسة الشحن قبل أرشفة رقم الشاصي')
            row = c.execute('UPDATE ev2.mac_vehicle_registry SET archived_at=now(),updated_at=now(),updated_by=%s WHERE vin=%s AND archived_at IS NULL RETURNING vin', (actor, vin)).fetchone()
            if not row:
                raise HTTPException(404, 'رقم الشاصي غير موجود أو مؤرشف')
            audit(c, actor, 'vehicle_registry_mac_archived', vin, {})
            return {'ok': True}

    @router.post('/api/vehicle-registry/mac/{vin}/restore', dependencies=[Depends(require_write)])
    def restore_mac_vehicle(vin: str, actor=Depends(admin_auth)):
        vin = vin.strip().upper()
        with app.state.store.pool.connection() as c:
            lock(c)
            row = c.execute('UPDATE ev2.mac_vehicle_registry SET archived_at=NULL,updated_at=now(),updated_by=%s WHERE vin=%s AND archived_at IS NOT NULL AND retired_at115 IS NULL RETURNING vin', (actor, vin)).fetchone()
            if not row:
                raise HTTPException(404, 'رقم الشاصي غير موجود أو مفعّل')
            audit(c, actor, 'vehicle_registry_mac_restored', vin, {})
            return {'ok': True}

    app.include_router(router)
