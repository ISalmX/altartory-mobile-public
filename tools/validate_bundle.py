"""Offline bundle checks only — NOT a Swift compiler or device test."""
from pathlib import Path
import plistlib,json,re,xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[1]
info=plistlib.loads((ROOT/'AlTartoryEV/Info.plist').read_bytes())
assert info['WKAppBoundDomains']==['manage.altartoryev.com']
assert info['NSAppTransportSecurity']['NSAllowsArbitraryLoads'] is False
assert 'NSCameraUsageDescription' in info and 'NSMicrophoneUsageDescription' not in info
privacy=plistlib.loads((ROOT/'AlTartoryEV/PrivacyInfo.xcprivacy').read_bytes())
assert privacy['NSPrivacyTracking'] is False
assert privacy['NSPrivacyCollectedDataTypes']
for content in (ROOT/'AlTartoryEV/Assets.xcassets').rglob('Contents.json'):
    doc=json.loads(content.read_text())
    for image in doc.get('images',[]):
        if 'filename' in image:assert (content.parent/image['filename']).is_file()
project=(ROOT/'AlTartoryEV.xcodeproj/project.pbxproj').read_text()
defined=re.findall(r'^([A-F0-9]{24}) = ',project,re.M)
assert len(defined)==len(set(defined))
referenced=set(re.findall(r'\b[A-F0-9]{24}\b',project))
assert referenced==set(defined)
for source in (ROOT/'AlTartoryEV').glob('*.swift'):assert 'path = "'+source.name+'"' in project
scheme=ET.parse(ROOT/'AlTartoryEV.xcodeproj/xcshareddata/xcschemes/AlTartoryEV.xcscheme')
assert scheme.find('TestAction/Testables/TestableReference') is not None
web=(ROOT/'AlTartoryEV/StationWebView.swift').read_text()
assert 'websiteDataStore = .default()' in web and 'limitsNavigationsToAppBoundDomains = true' in web
assert 'serverTrust' not in web and 'URLCredential' not in web
assert "'/customer/qr-scan'" in web and '/start' not in web
assert 'JSONSerialization.data(withJSONObject:' in web
assert 'runJavaScriptConfirmPanelWithMessage' in web and 'completionHandler(false)' in web
assert 'decisionHandler(.cancel)' in web
assert 'NSAllowsArbitraryLoads' not in web
assert 'UserDefaults' not in web
print('PASS: plist, privacy, assets, Xcode references/scheme, domain isolation, read-only QR selection and confirmation handlers.')
print('NOT CHECKED: Swift compilation, simulator, iPhone, signing, App Store acceptance.')
