#!/usr/bin/env python3
# Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
# SPDX-License-Identifier: GPL-3.0-only
# Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
"""Generates a clean, self-contained NinebotDash.xcodeproj for iOS 16.0+."""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJ_DIR = os.path.join(ROOT, "NinebotDash.xcodeproj")
SCHEME_DIR = os.path.join(PROJ_DIR, "xcshareddata", "xcschemes")
os.makedirs(SCHEME_DIR, exist_ok=True)


def uid(name: str) -> str:
    return hashlib.sha1(f"NinebotDash::{name}".encode()).hexdigest()[:24].upper()


def collect_swift_sources(rel_root: str) -> list[str]:
    base = os.path.join(ROOT, rel_root)
    out = []
    for dirpath, _, filenames in os.walk(base):
        for f in filenames:
            if f.endswith(".swift"):
                full = os.path.join(dirpath, f)
                rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
                out.append(rel)
    return sorted(out)


def collect_resource_files(rel_root: str) -> list[str]:
    base = os.path.join(ROOT, rel_root)
    if not os.path.isdir(base):
        return []
    out = []
    for dirpath, _, filenames in os.walk(base):
        for f in filenames:
            if f.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".ttf", ".otf")):
                full = os.path.join(dirpath, f)
                rel = os.path.relpath(full, ROOT).replace(os.sep, "/")
                out.append(rel)
    return sorted(out)


def collect_legal_files() -> list[str]:
    out = []
    for name in ("LICENSE", "NOTICE"):
        if os.path.isfile(os.path.join(ROOT, name)):
            out.append(name)
    return out


core_files = collect_swift_sources("Sources/NinebotDashCore")
core_resources = collect_resource_files("Sources/NinebotDashCore/Resources")
legal_files = collect_legal_files()
ios_files = collect_swift_sources("iOSApp")
all_sources = core_files + ios_files

# IDs
project_id = uid("project")
main_group_id = uid("group:main")
core_group_id = uid("group:core")
ios_group_id = uid("group:ios")
products_group_id = uid("group:products")
app_product_id = uid("product:NinebotDash.app")
app_target_id = uid("target:NinebotDash")
sources_phase_id = uid("phase:sources")
frameworks_phase_id = uid("phase:frameworks")
resources_phase_id = uid("phase:resources")
proj_cfg_list_id = uid("cfglist:project")
proj_debug_id = uid("cfg:project:debug")
proj_release_id = uid("cfg:project:release")
target_cfg_list_id = uid("cfglist:target")
target_debug_id = uid("cfg:target:debug")
target_release_id = uid("cfg:target:release")
info_plist_ref_id = uid("fileref:iOSApp/Info.plist")
assets_ref_id = uid("fileref:iOSApp/Assets.xcassets")
assets_build_id = uid("buildfile:iOSApp/Assets.xcassets")

build_files = [
    f"\t\t{assets_build_id} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref_id} /* Assets.xcassets */; }};"
]
file_refs = [
    f'\t\t{info_plist_ref_id} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = "Info.plist"; path = "iOSApp/Info.plist"; sourceTree = "<group>"; }};',
    f'\t\t{assets_ref_id} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; name = "Assets.xcassets"; path = "iOSApp/Assets.xcassets"; sourceTree = "<group>"; }};',
    f'\t\t{app_product_id} /* NinebotDash.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "NinebotDash.app"; sourceTree = BUILT_PRODUCTS_DIR; }};',
]
source_build_ids = []
resource_build_ids = [
    f"\t\t\t\t{assets_build_id} /* Assets.xcassets in Resources */,"
]
core_children = []
ios_children = [
    f"\t\t\t\t{info_plist_ref_id} /* Info.plist */,",
    f"\t\t\t\t{assets_ref_id} /* Assets.xcassets */,",
]

for path in all_sources:
    name = os.path.basename(path)
    fref = uid(f"fileref:{path}")
    bfile = uid(f"buildfile:{path}")
    file_refs.append(
        f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{name}"; path = "{path}"; sourceTree = "<group>"; }};'
    )
    build_files.append(
        f"\t\t{bfile} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};"
    )
    source_build_ids.append(f"\t\t\t\t{bfile} /* {name} in Sources */,")
    if path.startswith("Sources/NinebotDashCore/"):
        core_children.append(f"\t\t\t\t{fref} /* {name} */,")
    else:
        ios_children.append(f"\t\t\t\t{fref} /* {name} */,")

for path in core_resources:
    name = os.path.basename(path)
    fref = uid(f"fileref:{path}")
    bfile = uid(f"buildfile:{path}")
    lower_name = name.lower()
    if lower_name.endswith(".png"):
        ftype = "image.png"
    elif lower_name.endswith((".ttf", ".otf")):
        ftype = "file"
    else:
        ftype = "image.jpeg"
    file_refs.append(
        f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; name = "{name}"; path = "{path}"; sourceTree = "<group>"; }};'
    )
    build_files.append(
        f"\t\t{bfile} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};"
    )
    resource_build_ids.append(f"\t\t\t\t{bfile} /* {name} in Resources */,")
    core_children.append(f"\t\t\t\t{fref} /* {name} */,")

legal_children = []
for path in legal_files:
    name = os.path.basename(path)
    fref = uid(f"fileref:{path}")
    bfile = uid(f"buildfile:{path}")
    file_refs.append(
        f'\t\t{fref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = text; name = "{name}"; path = "{path}"; sourceTree = "<group>"; }};'
    )
    build_files.append(
        f"\t\t{bfile} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {fref} /* {name} */; }};"
    )
    resource_build_ids.append(f"\t\t\t\t{bfile} /* {name} in Resources */,")
    legal_children.append(f"\t\t\t\t{fref} /* {name} */,")

main_children = [
    f"\t\t\t\t{core_group_id} /* NinebotDashCore */,",
    f"\t\t\t\t{ios_group_id} /* iOSApp */,",
    *legal_children,
    f"\t\t\t\t{products_group_id} /* Products */,",
]

pbxproj = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{frameworks_phase_id} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{main_group_id} = {{
			isa = PBXGroup;
			children = (
{chr(10).join(main_children)}
			);
			sourceTree = "<group>";
		}};
		{core_group_id} /* NinebotDashCore */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(core_children)}
			);
			name = NinebotDashCore;
			sourceTree = "<group>";
		}};
		{ios_group_id} /* iOSApp */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(ios_children)}
			);
			name = iOSApp;
			sourceTree = "<group>";
		}};
		{products_group_id} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{app_product_id} /* NinebotDash.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{app_target_id} /* NinebotDash */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {target_cfg_list_id} /* Build configuration list for PBXNativeTarget "NinebotDash" */;
			buildPhases = (
				{sources_phase_id} /* Sources */,
				{frameworks_phase_id} /* Frameworks */,
				{resources_phase_id} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = NinebotDash;
			productName = NinebotDash;
			productReference = {app_product_id} /* NinebotDash.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{project_id} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					{app_target_id} = {{
						CreatedOnToolsVersion = 16.0;
					}};
				}};
			}};
			buildConfigurationList = {proj_cfg_list_id} /* Build configuration list for PBXProject "NinebotDash" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = zh_CN;
			hasScannedForEncodings = 0;
			knownRegions = (
				zh_CN,
				en,
				Base,
			);
			mainGroup = {main_group_id};
			productRefGroup = {products_group_id} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{app_target_id} /* NinebotDash */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{resources_phase_id} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(resource_build_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{sources_phase_id} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(source_build_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{proj_debug_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_TESTABILITY = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{proj_release_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_VERSION = 5.0;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{target_debug_id} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 34;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = iOSApp/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.7.1;
				PRODUCT_BUNDLE_IDENTIFIER = com.zyfzsi.ninebotdash;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{target_release_id} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 34;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = iOSApp/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.7.1;
				PRODUCT_BUNDLE_IDENTIFIER = com.zyfzsi.ninebotdash;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{proj_cfg_list_id} /* Build configuration list for PBXProject "NinebotDash" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{proj_debug_id} /* Debug */,
				{proj_release_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{target_cfg_list_id} /* Build configuration list for PBXNativeTarget "NinebotDash" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{target_debug_id} /* Debug */,
				{target_release_id} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {project_id} /* Project object */;
}}
"""

with open(os.path.join(PROJ_DIR, "project.pbxproj"), "w", encoding="utf-8") as f:
    f.write(pbxproj)

scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{app_target_id}" BuildableName = "NinebotDash.app" BlueprintName = "NinebotDash" ReferencedContainer = "container:NinebotDash.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{app_target_id}" BuildableName = "NinebotDash.app" BlueprintName = "NinebotDash" ReferencedContainer = "container:NinebotDash.xcodeproj"/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"/>
</Scheme>
"""

with open(os.path.join(SCHEME_DIR, "NinebotDash.xcscheme"), "w", encoding="utf-8") as f:
    f.write(scheme)

print(f"Generated {PROJ_DIR}/project.pbxproj with {len(all_sources)} Swift sources, {len(core_resources)} theme resources, {len(legal_files)} legal docs, and Assets.xcassets.")
