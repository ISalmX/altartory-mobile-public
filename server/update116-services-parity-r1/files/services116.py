"""Web/native service parity. No charging commands or financial writes."""
from pathlib import Path
from typing import Literal
from uuid import UUID
from fastapi import Depends, HTTPException, Query
from fastapi.responses import FileResponse, Response
from staff19 import principal, require_role
from customer_api import customer_authenticated


def attach_services116(app):
    @app.get('/customer/coupons116/{coupon_id}/qr.svg')
    def coupon_qr116(coupon_id: UUID, person=Depends(customer_authenticated)):
        rows = app.state.store.query('SELECT id FROM ev2.mobile_coupons113 WHERE id=%s AND customer_id=%s', (coupon_id,person['id']))
        if not rows:
            raise HTTPException(404, 'الكوبون غير موجود')
        import io, qrcode
        from qrcode.image.svg import SvgPathImage
        output = io.BytesIO()
        qrcode.make('tartory-coupon:'+str(coupon_id), image_factory=SvgPathImage, box_size=8, border=4).save(output)
        return Response(output.getvalue(), media_type='image/svg+xml', headers={'Cache-Control':'no-store'})

    @app.get('/assets116/{asset:path}', include_in_schema=False)
    def asset116(asset: str):
        base = Path('static').resolve()
        allowed = {'update116.js', 'update116.css'}
        if asset not in allowed and not asset.startswith('vendor116/'):
            raise HTTPException(404, 'Not found')
        path = (base / asset).resolve()
        if not path.is_relative_to(base) or not path.is_file():
            raise HTTPException(404, 'Not found')
        return FileResponse(path)

    @app.middleware('http')
    async def map_policy116(request, call_next):
        response = await call_next(request)
        if request.url.path == '/':
            policy = response.headers.get('Content-Security-Policy', "default-src 'self'")
            # Only raster map tiles are external. Scripts/styles remain on this server.
            if 'img-src' not in policy:
                policy += "; img-src 'self' data: blob: https://tile.openstreetmap.org"
            response.headers['Content-Security-Policy'] = policy
        return response

    @app.get('/staff/service-center116')
    def requests116(status: Literal['new','in_progress','resolved','rejected'] | None = None,
                    kind: Literal['help','rescue','rating'] | None = None,
                    q: str = Query('', max_length=100), offset: int = Query(0, ge=0),
                    person=Depends(principal)):
        require_role(person, 'owner', 'manager', 'attendant')
        where = """WHERE (%s::text IS NULL OR x.status=%s) AND (%s::text IS NULL OR x.kind=%s)
          AND (%s='' OR c.full_name ILIKE %s OR c.phone ILIKE %s OR coalesce(v.plate_number,'') ILIKE %s)"""
        params = (status,status,kind,kind,q,'%'+q+'%','%'+q+'%','%'+q+'%')
        source = ''' FROM ev2.mobile_requests113 x JOIN ev2.customers c ON c.id=x.customer_id
          LEFT JOIN ev2.vehicles v ON v.id=x.vehicle_id '''
        summary = app.state.store.query('SELECT count(*) AS total'+source+where, params)[0]
        items = app.state.store.query('''SELECT x.id,x.kind,x.message,x.charger_id,x.session_id,x.vehicle_id,
          x.latitude,x.longitude,x.rating,x.status,x.staff_note,x.created_at,x.updated_at,
          (x.photo IS NOT NULL) AS has_photo,c.full_name,c.phone,v.plate_number'''+source+where+
          ' ORDER BY x.created_at DESC,x.id DESC LIMIT 50 OFFSET %s', params+(offset,))
        return {'items': items, 'total': summary['total'], 'offset': offset, 'limit': 50}

    @app.get('/staff/coupon-history116')
    def coupons116(q: str = Query('', max_length=100), offset: int = Query(0, ge=0),
                   person=Depends(principal)):
        require_role(person, 'owner', 'manager', 'attendant')
        source = ''' FROM ev2.mobile_coupons113 x JOIN ev2.customers c ON c.id=x.customer_id
          WHERE (%s='' OR c.full_name ILIKE %s OR c.phone ILIKE %s OR x.session_id::text=%s)'''
        params = (q, '%'+q+'%', '%'+q+'%', q)
        total = app.state.store.query('SELECT count(*) AS count'+source, params)[0]['count']
        rows = app.state.store.query('''SELECT x.id,x.session_id,x.title,x.choices,x.created_at,
          x.expires_at,x.used_at,x.used_choice,c.full_name,c.phone'''+source+
          ' ORDER BY x.created_at DESC,x.id DESC LIMIT 50 OFFSET %s', params+(offset,))
        return {'items': rows, 'total': total, 'offset': offset, 'limit': 50}
