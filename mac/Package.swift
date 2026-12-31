// swift-tools-version:6.0
import PackageDescription

// Rdzeń (liblibrustdesk.dylib) i łącznik buduje mac/zbuduj.sh; tu tylko okno.
let package = Package(
    name: "Deviceomatic",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CRdzen"),
        .executableTarget(name: "Deviceomatic", dependencies: ["CRdzen"], swiftSettings: [.swiftLanguageMode(.v5)],
                          linkerSettings: [.unsafeFlags(["-Lwynik", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    ]
)
