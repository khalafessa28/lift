#!/usr/bin/env python3
"""Generate Lift.xcodeproj/project.pbxproj with folder-synchronized groups.

Bootstrap only: the project now carries Xcode 27.2 settings and the watch target (phase 2W) and is
edited in place. Do not re-run it on the real project.
"""
import sys, pathlib

root = pathlib.Path(sys.argv[1])

def i(n):  # 24-char hex id
    return f"AA000000000000000000{n:04X}"

PRJ, MAIN, PRODUCTS = i(1), i(2), i(3)
APP_REF, TEST_REF, ENT_REF = i(10), i(11), i(12)
APP_T, TEST_T = i(20), i(21)
SRC_A, FWK_A, RES_A, SRC_T, FWK_T, RES_T = i(30), i(31), i(32), i(33), i(34), i(35)
PROXY, DEP = i(40), i(41)
CFL_P, CFL_A, CFL_T = i(50), i(51), i(52)
C_PD, C_PR, C_AD, C_AR, C_TD, C_TR = i(60), i(61), i(62), i(63), i(64), i(65)

app_folders = ["App", "Models", "Engine", "Library", "Features", "Health", "Network", "Resources"]
test_folders = ["Tests"]
sync = {name: i(100 + n) for n, name in enumerate(app_folders + test_folders)}

def sync_groups():
    return "\n".join(
        f'\t\t{sid} /* {name} */ = {{isa = PBXFileSystemSynchronizedRootGroup; path = {name}; sourceTree = "<group>"; }};'
        for name, sid in sync.items())

def ids(names):
    return ", ".join(sync[n] for n in names)

project_common = """				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ANALYZER_NONNULL = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				CLANG_WARN_DOCUMENTATION_COMMENTS = YES;
				CLANG_WARN_UNGUARDED_AVAILABILITY = YES_AGGRESSIVE;
				COPY_PHASE_STRIP = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_NO_COMMON_BLOCKS = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 26.0;
				LOCALIZATION_PREFERS_STRING_CATALOGS = YES;
				SDKROOT = iphoneos;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 6.0;
				SWIFT_STRICT_CONCURRENCY = complete;
				TARGETED_DEVICE_FAMILY = 1;"""

app_common = """				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_ENTITLEMENTS = Lift.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 63NPNKDLTT;
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_KEY_CFBundleDisplayName = Lift;
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.healthcare-fitness";
				INFOPLIST_KEY_NSCameraUsageDescription = "Lift uses the camera to scan barcodes and nutrition labels, and to photograph a meal you want to log.";
				INFOPLIST_KEY_NSHealthShareUsageDescription = "Lift reads your step count and body weight to show your daily activity and progress. Nothing leaves your device.";
				INFOPLIST_KEY_NSHealthUpdateUsageDescription = "Lift saves the body weight you log so it appears in the Health app.";
				INFOPLIST_KEY_NSMicrophoneUsageDescription = "Lift listens only while the mic button is on, to understand requests like log a meal. Speech is turned into text on this iPhone.";
				INFOPLIST_KEY_NSSpeechRecognitionUsageDescription = "Speech is recognized on this iPhone only, so the assistant can understand what you say.";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = UIInterfaceOrientationPortrait;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 0.1;
				PRODUCT_BUNDLE_IDENTIFIER = dev.personal.lift.63npnk;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
				SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD = NO;"""

test_common = """				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 63NPNKDLTT;
				GENERATE_INFOPLIST_FILE = YES;
				MARKETING_VERSION = 0.1;
				PRODUCT_BUNDLE_IDENTIFIER = dev.personal.lift.63npnk.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Lift.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Lift";"""

def cfg(cid, name, body):
    return f"""		{cid} /* {name} */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
{body}
			}};
			name = {name};
		}};"""

proj_debug = project_common + """
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_TESTABILITY = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				ONLY_ACTIVE_ARCH = YES;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";"""
proj_release = project_common + """
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				SWIFT_COMPILATION_MODE = wholemodule;
				VALIDATE_PRODUCT = YES;"""

out = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 77;
	objects = {{

/* Begin PBXContainerItemProxy section */
		{PROXY} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PRJ} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {APP_T};
			remoteInfo = Lift;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
		{APP_REF} /* Lift.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Lift.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{TEST_REF} /* LiftTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = LiftTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
		{ENT_REF} /* Lift.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Lift.entitlements; sourceTree = "<group>"; }};
/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
{sync_groups()}
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
		{FWK_A} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{FWK_T} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{MAIN} = {{
			isa = PBXGroup;
			children = (
				{", ".join(sync[n] for n in app_folders + test_folders)},
				{ENT_REF},
				{PRODUCTS},
			);
			sourceTree = "<group>";
		}};
		{PRODUCTS} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{APP_REF},
				{TEST_REF},
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{APP_T} /* Lift */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CFL_A};
			buildPhases = (
				{SRC_A},
				{FWK_A},
				{RES_A},
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				{ids(app_folders)},
			);
			name = Lift;
			packageProductDependencies = (
			);
			productName = Lift;
			productReference = {APP_REF};
			productType = "com.apple.product-type.application";
		}};
		{TEST_T} /* LiftTests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CFL_T};
			buildPhases = (
				{SRC_T},
				{FWK_T},
				{RES_T},
			);
			buildRules = (
			);
			dependencies = (
				{DEP},
			);
			fileSystemSynchronizedGroups = (
				{ids(test_folders)},
			);
			name = LiftTests;
			packageProductDependencies = (
			);
			productName = LiftTests;
			productReference = {TEST_REF};
			productType = "com.apple.product-type.bundle.unit-test";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{PRJ} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 2700;
				LastUpgradeCheck = 2700;
				TargetAttributes = {{
					{APP_T} = {{
						CreatedOnToolsVersion = 27.0;
					}};
					{TEST_T} = {{
						CreatedOnToolsVersion = 27.0;
						TestTargetID = {APP_T};
					}};
				}};
			}};
			buildConfigurationList = {CFL_P};
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
				ar,
			);
			mainGroup = {MAIN};
			minimizedProjectReferenceProxies = 1;
			preferredProjectObjectVersion = 77;
			productRefGroup = {PRODUCTS};
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{APP_T},
				{TEST_T},
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{RES_A} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{RES_T} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{SRC_A} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{SRC_T} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{DEP} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {APP_T} /* Lift */;
			targetProxy = {PROXY} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
{cfg(C_PD, "Debug", proj_debug)}
{cfg(C_PR, "Release", proj_release)}
{cfg(C_AD, "Debug", app_common)}
{cfg(C_AR, "Release", app_common)}
{cfg(C_TD, "Debug", test_common)}
{cfg(C_TR, "Release", test_common)}
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{CFL_P} /* Build configuration list for PBXProject "Lift" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{C_PD},
				{C_PR},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CFL_A} /* Build configuration list for PBXNativeTarget "Lift" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{C_AD},
				{C_AR},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CFL_T} /* Build configuration list for PBXNativeTarget "LiftTests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{C_TD},
				{C_TR},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {PRJ} /* Project object */;
}}
"""
(root / "Lift.xcodeproj" / "project.pbxproj").write_text(out)

scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2700" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{APP_T}" BuildableName = "Lift.app" BlueprintName = "Lift" ReferencedContainer = "container:Lift.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO" parallelizable = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{TEST_T}" BuildableName = "LiftTests.xctest" BlueprintName = "LiftTests" ReferencedContainer = "container:Lift.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{APP_T}" BuildableName = "Lift.app" BlueprintName = "Lift" ReferencedContainer = "container:Lift.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{APP_T}" BuildableName = "Lift.app" BlueprintName = "Lift" ReferencedContainer = "container:Lift.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
(root / "Lift.xcodeproj" / "xcshareddata" / "xcschemes" / "Lift.xcscheme").write_text(scheme)
print("ok")
