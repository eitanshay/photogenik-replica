# Generates solo/ios/Solo.xcodeproj from the sources on disk.
# Run from solo/ios:  gem install xcodeproj && ruby scripts/generate_project.rb
require 'xcodeproj'
require 'fileutils'

ROOT = File.expand_path('..', __dir__)
PROJECT_PATH = File.join(ROOT, 'Solo.xcodeproj')
BUNDLE_ID = ENV.fetch('BUNDLE_ID', 'com.eitanshay.solo')

FileUtils.rm_rf(PROJECT_PATH)
project = Xcodeproj::Project.new(PROJECT_PATH)
project.root_object.attributes['LastUpgradeCheck'] = '2600'
project.root_object.attributes['LastSwiftUpdateCheck'] = '2600'

app = project.new_target(:application, 'Solo', :ios, '17.0')

# Drop the SDK-pinned Foundation.framework reference the gem adds; Swift links system frameworks automatically.
app.frameworks_build_phase.files.to_a.each do |bf|
  ref = bf.file_ref
  bf.remove_from_project
  ref.remove_from_project if ref
end

def add_children(group, target, dir)
  Dir.glob(File.join(dir, '*')).sort.each do |path|
    name = File.basename(path)
    if File.directory?(path) && !name.end_with?('.xcassets')
      add_children(group.new_group(name, name), target, path)
    else
      ref = group.new_reference(path)
      ref.path = name
      ref.source_tree = '<group>'
      case File.extname(name)
      when '.swift' then target.source_build_phase.add_file_reference(ref)
      when '.xcassets', '.ttf' then target.resources_build_phase.add_file_reference(ref)
      end
    end
  end
end

add_children(project.main_group.new_group('Solo', 'Solo'), app, File.join(ROOT, 'Solo'))
# The teaching engine, compiled straight into the app. The same files are unit-tested by SoloCore/Package.swift.
add_children(project.main_group.new_group('SoloCore', 'SoloCore/Sources/SoloCore'), app, File.join(ROOT, 'SoloCore', 'Sources', 'SoloCore'))

app.build_configurations.each do |config|
  s = config.build_settings
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['SUPPORTS_MACCATALYST'] = 'NO'
  s['SUPPORTED_PLATFORMS'] = 'iphoneos iphonesimulator'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = ''
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['MARKETING_VERSION'] = '1.0'
  s['VERSIONING_SYSTEM'] = 'apple-generic'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['SWIFT_EMIT_LOC_STRINGS'] = 'NO'
  s['ENABLE_USER_SCRIPT_SANDBOXING'] = 'YES'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE_ID
  s['PRODUCT_NAME'] = 'Solo'
  s['INFOPLIST_FILE'] = 'Solo/Info.plist'
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
  s['ENABLE_PREVIEWS'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks']
  # The DSP loops are hot; optimize them even in Debug so on-device testing feels real.
  s['SWIFT_OPTIMIZATION_LEVEL'] = '-O' if config.name == 'Debug'
end

project.build_configurations.each do |config|
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['CURRENT_PROJECT_VERSION'] = '1'
  config.build_settings['VERSIONING_SYSTEM'] = 'apple-generic'
end

project.save

scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, nil, launch_target: true)
scheme.save_as(PROJECT_PATH, 'Solo', true)

puts "Generated #{PROJECT_PATH} (#{BUNDLE_ID})"
