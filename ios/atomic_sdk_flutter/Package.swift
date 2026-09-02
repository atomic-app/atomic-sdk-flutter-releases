// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "atomic_sdk_flutter",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .library(name: "atomic-sdk-flutter", targets: ["atomic_sdk_flutter"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/atomic-app/action-cards-swiftui-sdk-releases",
            exact: "26.2.0")
    ],
    targets: [
        .target(
            name: "atomic_sdk_flutter",
            dependencies: [
                .product(name: "AtomicSDK", package: "action-cards-swiftui-sdk-releases"),
                .product(name: "AtomicSwiftUISDK", package: "action-cards-swiftui-sdk-releases")
            ],
            resources: [
                .process("Resources")
            ]
        )
    ]
)
