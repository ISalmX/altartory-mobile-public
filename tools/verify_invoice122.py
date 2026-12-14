"""Exercise actual invoice preparation across quote/attribute variants and route scopes."""
from pathlib import Path
import subprocess,tempfile
r=Path(__file__).resolve().parents[1];s=(r/'AlTartoryEV/MainView.swift').read_text()
def block(start):
 a=s.index(start);return s[a:s.index('\n}\n',a)+3]
helpers=block('private func officialInvoicePath122(')+block('private func invoiceDocument122(')
checks=r'''
let logo=Data([1,2,3])
for source in ["<img src='/brand-logo.png'>", "<IMG SRC = \"/brand-logo.png?v=7\" alt='logo'>", "<img alt=\"logo\" src=\"https://manage.altartoryev.com/brand-logo.png\">"] {
 let html="<html><HEAD><link href=\"/invoice31.css?v=122\" rel='stylesheet'></HEAD><body>"+source+"<p>KEEP-4.002</p><script>window.print()</script><script src='/invoice31.js'></script></body></html>"
 let result=try invoiceDocument122(html:html,css:".test{content:'$1'}",logoData:logo)
 assert(result.contains("src=\"data:image/png;base64,AQID\""))
 assert(result.contains("KEEP-4.002") && result.contains(".test{content:'$1'}"))
 assert(!result.contains("<script") && !result.contains("<link"))
 assert(result.contains("default-src 'none'") && result.contains("img-src data:"))
}
do{_ = try invoiceDocument122(html:"<html></html>",css:"",logoData:logo);fatalError("Missing logo must not silently produce an unbranded invoice")}catch{}
do{_ = try invoiceDocument122(html:"<img src='/brand-logo.png'>",css:"",logoData:Data());fatalError("Missing image bytes must fail")}catch{}
for path in ["/api/invoices/42/print","/customer/invoices/42/print","/customer/fleet/invoices/42/print","/staff/fleet-invoice-requests/42/print","/api/invoices/42/print?v=122"]{assert(officialInvoicePath122(path))}
for path in ["https://other.example/api/invoices/42/print","/api/invoices/42/print/extra","/api/invoices/x/print","/api/sessions/42","/api/invoices/42/review"]{assert(!officialInvoicePath122(path))}
print("PASS: official invoice data retained; logo embedded for both quote styles and versioned URLs; scripts removed; local-only resources; all four existing invoice routes covered")
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'invoice122.swift';p.write_text('import Foundation\nenum StationAPIError:Error{case message(String)}\n'+helpers.replace('private ','')+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
