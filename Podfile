# Uncomment the next line to define a global platform for your project
platform :ios, '12.0'

# Comment the next line if you don't want to use dynamic frameworks
use_frameworks!

workspace 'AEPEdge'
project 'AEPEdge.xcodeproj'

pod 'SwiftLint', '0.52.0'

def core_pods
  pod 'AEPCore'
end

def edge_pods
    pod 'AEPEdgeIdentity'
    pod 'AEPEdgeConsent'
    pod 'AEPEdge', '5.1.0'
end

target 'AEPEdge' do
  core_pods
end

target 'UnitTests' do
  core_pods
  # No AEPTestUtils tag is published compatible with AEPCore >= 5.8.0 (required by AEPMessaging);
  # tracking main until a newer testutils-* tag exists.
  pod 'AEPTestUtils', :git => 'https://github.com/adobe/aepsdk-core-ios.git', :branch => 'main'
end

target 'UpstreamIntegrationTests' do
  core_pods
  edge_pods
  # No AEPTestUtils tag is published compatible with AEPCore >= 5.8.0 (required by AEPMessaging);
  # tracking main until a newer testutils-* tag exists.
  pod 'AEPTestUtils', :git => 'https://github.com/adobe/aepsdk-core-ios.git', :branch => 'main'
end

target 'FunctionalTests' do
  core_pods
  edge_pods
  pod 'AEPOptimize'
  # No AEPTestUtils tag is published compatible with AEPCore >= 5.8.0 (required by AEPMessaging);
  # tracking main until a newer testutils-* tag exists.
  pod 'AEPTestUtils', :git => 'https://github.com/adobe/aepsdk-core-ios.git', :branch => 'main'
end

target 'TestAppiOS' do
  core_pods
  edge_pods
  pod 'AEPAssurance'
  pod 'AEPOptimize'
  pod 'AEPMessaging'
  pod 'AEPEdgeMedia'
end

target 'TestApptvOS' do
  core_pods
  edge_pods
end

post_install do |pi|
  pi.pods_project.targets.each do |t|
    t.build_configurations.each do |bc|
        bc.build_settings['TVOS_DEPLOYMENT_TARGET'] = '12.0'
        bc.build_settings['SUPPORTED_PLATFORMS'] = 'iphoneos iphonesimulator appletvos appletvsimulator'
        bc.build_settings['TARGETED_DEVICE_FAMILY'] = "1,2,3"
    end
  end
end
