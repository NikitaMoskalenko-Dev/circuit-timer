import ProjectDescription

let bundleID = "com.nkitamoskalenko.circuittimer.prototype"
let settings: SettingsDictionary = [
    "SWIFT_VERSION": "6.0", "DEVELOPMENT_TEAM": "7USD4UF8Y2", "CODE_SIGN_STYLE": "Automatic",
    "EXCLUDED_SOURCE_FILE_NAMES": "Bundle+*.swift", "SWIFT_EMIT_LOC_STRINGS": "YES",
]
let project = Project(name: "CircuitTimer", targets: [
    Target(name: "CircuitTimer", platform: .iOS, product: .app, bundleId: bundleID,
           deploymentTarget: .iOS(targetVersion: "17.0", devices: .iphone),
           infoPlist: .extendingDefault(with: [
            "CFBundleDisplayName": "Circuit Lab", "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "1",
            "NSSupportsLiveActivities": true, "UIBackgroundModes": ["audio"],
            "NSHealthUpdateUsageDescription": "Circuit Timer runs your workout as a workout session so the timer, signals and Lock Screen card keep going while the phone is locked. No health data is read and no workout is saved.",
            "NSHealthShareUsageDescription": "This prototype does not request access to read health data.",
            "UILaunchScreen": [:], "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
            "LSSupportsOpeningDocumentsInPlace": true, "UIFileSharingEnabled": true,
            "CFBundleURLTypes": [["CFBundleURLSchemes": ["circuitlab"]]],
           ]), sources: ["App/**", "Shared/**", "Domain/Sources/**"], resources: ["Resources/**"],
           entitlements: "Entitlements/App.entitlements",
           dependencies: [.target(name: "CircuitTimerWidgets")],
           settings: Settings(base: settings.merging(["SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) CIRCUIT_APP"]) { $1 })),
    Target(name: "CircuitTimerWidgets", platform: .iOS, product: .appExtension, bundleId: bundleID + ".widgets",
           deploymentTarget: .iOS(targetVersion: "17.0", devices: .iphone),
           infoPlist: .extendingDefault(with: [
            "CFBundleDisplayName": "Circuit Timer", "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "1",
            "NSExtension": ["NSExtensionPointIdentifier": "com.apple.widgetkit-extension"],
           ]), sources: ["Widgets/**", "Shared/**"], resources: ["Resources/Localizable.xcstrings"],
           settings: Settings(base: settings.merging(["APPLICATION_EXTENSION_API_ONLY": "YES"]) { $1 })),
], schemes: [Scheme(name: "CircuitTimer", shared: true, buildAction: BuildAction(targets: ["CircuitTimer"]), runAction: RunAction(executable: "CircuitTimer"))])
