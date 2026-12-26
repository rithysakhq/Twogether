// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TwogetherKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "TwogetherKit", targets: ["TwogetherKit"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", exact: "2.56.0")
    ],
    targets: [
        .target(name: "TwogetherKit", dependencies: [
            .product(name: "PostgREST", package: "supabase-swift")
        ]),
        .testTarget(name: "TwogetherKitTests", dependencies: ["TwogetherKit"])
    ]
)
