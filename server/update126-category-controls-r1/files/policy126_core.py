"""Pure category policy and continuous-current state machine; no IO."""
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation
import copy

CATEGORIES = {'chinese':'الصيني','korean':'الكوري','tesla':'تسلا','european':'الأوروبي'}
TYPES = ('GBT','CCS1','CCS2','NACS','Type2')


def defaults():
    return {'mapping':{'GBT':'chinese','NACS':'tesla','CCS1':None,'CCS2':None,'Type2':None},
            'groups':{key:{'limits_enabled':False,'mode':'either','soc_limit':80,
                          'minutes_limit':30,'low_enabled':False,'amps_limit':30,
                          'low_seconds':120,'startup_seconds':60} for key in CATEGORIES}}


def clean_config(config):
    if not isinstance(config,dict) or set(config)!= {'mapping','groups'}:
        raise ValueError('بنية الإعدادات غير صالحة')
    if set(config['mapping'])!=set(TYPES) or set(config['groups'])!=set(CATEGORIES):
        raise ValueError('أكمل الفئات وأنواع الموصلات')
    for kind,group in config['mapping'].items():
        if group is not None and group not in CATEGORIES:raise ValueError('فئة المنفذ غير صالحة')
    expected=set(defaults()['groups']['chinese'])
    for group,p in config['groups'].items():
        if not isinstance(p,dict) or set(p)!=expected:raise ValueError('حقول الفئة غير مكتملة')
        for key in ('limits_enabled','low_enabled'):
            if type(p[key]) is not bool:raise ValueError('التفعيل يجب أن يكون تشغيل أو إيقاف')
        if p['mode'] not in ('soc','time','either'):raise ValueError('وضع الفصل غير صالح')
        for key,minimum,maximum in [('soc_limit',1,100),('minutes_limit',5,240),
                                   ('amps_limit',1,1000),('low_seconds',15,900),('startup_seconds',30,300)]:
            if type(p[key]) is not int or not minimum<=p[key]<=maximum:
                raise ValueError('القيمة خارج المجال: '+key)
        if (p['limits_enabled'] or p['low_enabled']) and group not in config['mapping'].values():
            raise ValueError('اربط الفئة بموصلاتها قبل تفعيلها: '+CATEGORIES[group])
    return copy.deepcopy(config)


def number(value):
    try:
        n=Decimal(str(value))
        return n if n.is_finite() and n>=0 else None
    except (InvalidOperation,ValueError,TypeError):return None


def telemetry(rows,started,now):
    """Rows newest first; exact session/connector filtering is enforced by SQL."""
    result={}
    for row in rows:
        at=row['sampled_at'];sample=row['sample']
        if at.tzinfo is None or at<started or at>now or (now-at).total_seconds()>30:continue
        if sample.get('phase') or sample.get('format','Raw')!='Raw':continue
        meas=sample.get('measurand');value=number(sample.get('value'))
        if value is None:continue
        if meas=='Current.Import' and sample.get('location','Outlet')=='Outlet':
            unit=sample.get('unit','A')
            if unit not in ('A','mA'):continue
            value=value/(1000 if unit=='mA' else 1)
            if value>10000:continue
            key='current_a'
        elif meas=='SoC' and sample.get('unit','Percent')=='Percent' and value<=100:
            key='soc_percent'
        else:continue
        if key not in result:result[key]={'value':float(value),'at':at.isoformat()}
    return result


def limit_reason(policy,reading,started,now):
    if not policy.get('limits_enabled') or now<started:return None
    if policy['mode'] in ('soc','either') and 'soc_percent' in reading:
        if reading['soc_percent']['value']>=policy['soc_limit']:return 'limit_soc'
    if policy['mode'] in ('time','either') and (now-started).total_seconds()>=policy['minutes_limit']*60:
        return 'limit_time'
    return None


def low_current(policy,state,reading,started,now,charging):
    """Observe sample time, not repeated polling; gaps break continuity.

    One event per episode; recovery needs >= threshold+2A for 30 measured seconds.
    Stale/missing current is unknown, never a zero-A measurement.
    """
    state=copy.deepcopy(state or {})
    count=state.get('episode',0)
    usable=(policy.get('low_enabled') and charging and
            (now-started).total_seconds()>=policy['startup_seconds'] and
            'current_a' in reading)
    if not usable:return {'episode':count,'active':False},None
    at=datetime.fromisoformat(reading['current_a']['at'])
    previous=datetime.fromisoformat(state['last']) if state.get('last') else None
    if previous and at<=previous:return state,None
    if previous and (at-previous).total_seconds()>30:state={'episode':count,'active':False}
    state['last']=at.isoformat()
    value=reading['current_a']['value'];threshold=policy['amps_limit']
    if value<threshold:
        state.pop('recovery',None)
        state.setdefault('since',at.isoformat())
        if not state.get('active') and (at-datetime.fromisoformat(state['since'])).total_seconds()>=policy['low_seconds']:
            state['active']=True;state['episode']=count+1
            return state,'low_current'
    elif value>=threshold+2:
        if state.get('active'):
            state.setdefault('recovery',at.isoformat())
            if (at-datetime.fromisoformat(state['recovery'])).total_seconds()>=30:
                return {'episode':count,'last':at.isoformat(),'active':False},'current_recovered'
        else:state.pop('since',None)
    else:
        state.pop('recovery',None)
        if not state.get('active'):state.pop('since',None)
    return state,None


def stop_label(raw):
    return {'Remote':'إيقاف بأمر عن بعد','Local':'إيقاف محلي من الماكينة',
            'EVDisconnected':'فصل توصيل المركبة','PowerLoss':'انقطاع تغذية الماكينة',
            'EmergencyStop':'إيقاف طوارئ','HardReset':'إعادة تشغيل كاملة',
            'SoftReset':'إعادة تشغيل برمجية','DeAuthorized':'انتهاء التفويض'}.get(raw,'غير محدد')
