"""Deterministic, dependency-free Xcode project generation. No signing or server writes."""
from pathlib import Path
import hashlib,json

ROOT=Path(__file__).resolve().parents[1]
def ident(name):return hashlib.sha256(name.encode()).hexdigest()[:24].upper()
def q(value):return json.dumps(str(value),ensure_ascii=False)
objects=[]
def obj(name,isa,fields):
    key=ident(name);objects.append(f'{key} = {{isa = {isa}; {fields}}};');return key
def array(keys):return '('+','.join(keys)+',)'
def settings(values):return '{'+''.join(f'{key} = {q(value)};' for key,value in values.items())+'}'

app_sources=sorted((ROOT/'AlTartoryEV').glob('*.swift'))
test_sources=sorted((ROOT/'AlTartoryEVTests').glob('*.swift'))
resources=['Assets.xcassets','PrivacyInfo.xcprivacy']
app_refs=[];test_refs=[];app_builds=[];test_builds=[];resource_builds=[]
for path in app_sources+test_sources:
    rel=path.relative_to(ROOT).as_posix()
    ref=obj('file:'+rel,'PBXFileReference',f'lastKnownFileType = sourcecode.swift; path = {q(path.name)}; sourceTree = "<group>";')
    build=obj('build:'+rel,'PBXBuildFile',f'fileRef = {ref};')
    if path in app_sources:app_refs.append(ref);app_builds.append(build)
    else:test_refs.append(ref);test_builds.append(build)
for name in resources:
    ref=obj('resource:'+name,'PBXFileReference',f'lastKnownFileType = {"folder.assetcatalog" if name.endswith("xcassets") else "text.xml"}; path = {q(name)}; sourceTree = "<group>";')
    app_refs.append(ref);resource_builds.append(obj('build-resource:'+name,'PBXBuildFile',f'fileRef = {ref};'))
app_refs.append(obj('info','PBXFileReference','lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>";'))
product=obj('product','PBXFileReference','explicitFileType = wrapper.application; includeInIndex = 0; path = AlTartoryEV.app; sourceTree = BUILT_PRODUCTS_DIR;')
test_product=obj('test-product','PBXFileReference','explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = AlTartoryEVTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
app_group=obj('app-group','PBXGroup',f'children = {array(app_refs)}; path = AlTartoryEV; sourceTree = "<group>";')
test_group=obj('test-group','PBXGroup',f'children = {array(test_refs)}; path = AlTartoryEVTests; sourceTree = "<group>";')
products=obj('products','PBXGroup',f'children = {array([product,test_product])}; name = Products; sourceTree = "<group>";')
main=obj('main','PBXGroup',f'children = {array([app_group,test_group,products])}; sourceTree = "<group>";')
app_phases=[obj('app-sources','PBXSourcesBuildPhase',f'buildActionMask = 2147483647; files = {array(app_builds)}; runOnlyForDeploymentPostprocessing = 0;'),
            obj('app-frameworks','PBXFrameworksBuildPhase','buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;'),
            obj('app-resources','PBXResourcesBuildPhase',f'buildActionMask = 2147483647; files = {array(resource_builds)}; runOnlyForDeploymentPostprocessing = 0;')]
test_phases=[obj('test-sources','PBXSourcesBuildPhase',f'buildActionMask = 2147483647; files = {array(test_builds)}; runOnlyForDeploymentPostprocessing = 0;'),
             obj('test-frameworks','PBXFrameworksBuildPhase','buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;'),
             obj('test-resources','PBXResourcesBuildPhase','buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')]
def config_list(prefix,base):
    refs=[]
    for name in ('Debug','Release'):
        values={**base,'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if name=='Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if name=='Debug' else 'dwarf-with-dsym'}
        if name=='Debug':values['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='DEBUG'
        refs.append(obj(prefix+name,'XCBuildConfiguration',f'buildSettings = {settings(values)}; name = {name};'))
    return obj(prefix+'config-list','XCConfigurationList',f'buildConfigurations = {array(refs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
common={'IPHONEOS_DEPLOYMENT_TARGET':'16.0','SWIFT_VERSION':'5.0','SWIFT_STRICT_CONCURRENCY':'minimal','CLANG_ENABLE_MODULES':'YES','SDKROOT':'iphoneos','TARGETED_DEVICE_FAMILY':'1','CODE_SIGN_STYLE':'Automatic','ENABLE_USER_SCRIPT_SANDBOXING':'YES'}
project_configs=config_list('project-',common)
app_configs=config_list('app-',{**common,'PRODUCT_BUNDLE_IDENTIFIER':'com.altartoryev.station','PRODUCT_NAME':'$(TARGET_NAME)','INFOPLIST_FILE':'AlTartoryEV/Info.plist','GENERATE_INFOPLIST_FILE':'NO','ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon','CURRENT_PROJECT_VERSION':'1','MARKETING_VERSION':'1.0','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks'})
test_configs=config_list('tests-',{**common,'PRODUCT_BUNDLE_IDENTIFIER':'com.altartoryev.station.tests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES','TEST_HOST':'$(BUILT_PRODUCTS_DIR)/AlTartoryEV.app/AlTartoryEV','BUNDLE_LOADER':'$(TEST_HOST)','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks @loader_path/Frameworks'})
app_target=obj('app-target','PBXNativeTarget',f'buildConfigurationList = {app_configs}; buildPhases = {array(app_phases)}; buildRules = (); dependencies = (); name = AlTartoryEV; productName = AlTartoryEV; productReference = {product}; productType = "com.apple.product-type.application";')
proxy=obj('proxy','PBXContainerItemProxy',f'containerPortal = {ident("project")}; proxyType = 1; remoteGlobalIDString = {app_target}; remoteInfo = AlTartoryEV;')
dependency=obj('dependency','PBXTargetDependency',f'target = {app_target}; targetProxy = {proxy};')
test_target=obj('tests-target','PBXNativeTarget',f'buildConfigurationList = {test_configs}; buildPhases = {array(test_phases)}; buildRules = (); dependencies = {array([dependency])}; name = AlTartoryEVTests; productName = AlTartoryEVTests; productReference = {test_product}; productType = "com.apple.product-type.bundle.unit-test";')
project=obj('project','PBXProject',f'attributes = {{LastUpgradeCheck = 1600; TargetAttributes = {{{app_target} = {{CreatedOnToolsVersion = 16.0;}};{test_target} = {{CreatedOnToolsVersion = 16.0; TestTargetID = {app_target};}};}};}}; buildConfigurationList = {project_configs}; compatibilityVersion = "Xcode 14.0"; developmentRegion = ar; hasScannedForEncodings = 0; knownRegions = (ar,en,Base,); mainGroup = {main}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = {array([app_target,test_target])};')
directory=ROOT/'AlTartoryEV.xcodeproj';directory.mkdir(exist_ok=True)
(directory/'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+'\n'.join(objects)+f'\n}}; rootObject = {project}; }}\n')
scheme_dir=directory/'xcshareddata/xcschemes';scheme_dir.mkdir(parents=True,exist_ok=True)
def reference(key,product_name,target):return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{key}" BuildableName="{product_name}" BlueprintName="{target}" ReferencedContainer="container:AlTartoryEV.xcodeproj"/>'
ref=reference(app_target,'AlTartoryEV.app','AlTartoryEV');test_ref=reference(test_target,'AlTartoryEVTests.xctest','AlTartoryEVTests')
(scheme_dir/'AlTartoryEV.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{test_ref}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print('Generated Xcode project:',directory)
