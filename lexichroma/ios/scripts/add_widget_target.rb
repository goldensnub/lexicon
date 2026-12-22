#!/usr/bin/env ruby
# Adds (or repairs) the LexichromaWidget WidgetKit extension in Runner.xcodeproj.
# Idempotent: safe to re-run after `flutter create .` or manual project edits.
#
#   gem install --user-install xcodeproj
#   ruby ios/scripts/add_widget_target.rb
require 'xcodeproj'

IOS_DIR = File.expand_path('..', __dir__)
PROJECT_PATH = File.join(IOS_DIR, 'Runner.xcodeproj')
NAME = 'LexichromaWidget'
BUNDLE_ID = 'com.lexichroma.app.LexichromaWidget'
DEPLOYMENT = '17.0'

project = Xcodeproj::Project.open(PROJECT_PATH)
runner = project.targets.find { |t| t.name == 'Runner' } or abort 'Runner target not found'

# --- target ---------------------------------------------------------------
ext = project.targets.find { |t| t.name == NAME }
unless ext
  ext = project.new_target(:app_extension, NAME, :ios, DEPLOYMENT)
  puts "created target #{NAME}"
end

# Flutter's projects have Debug / Release / Profile; new_target only makes Debug / Release.
runner.build_configurations.each do |rc|
  next if ext.build_configuration_list[rc.name]
  config = ext.add_build_configuration(rc.name, rc.name == 'Debug' ? :debug : :release)
  puts "added #{rc.name} configuration to #{NAME}"
end

# --- files ----------------------------------------------------------------
group = project.main_group.find_subpath(NAME, true)
group.set_source_tree('SOURCE_ROOT')
group.set_path(NAME)
def file_ref(group, name)
  group.files.find { |f| f.path == name } || group.new_reference(name)
end
swift = file_ref(group, "#{NAME}.swift")
file_ref(group, 'Info.plist')
file_ref(group, "#{NAME}.entitlements")
ext.source_build_phase.add_file_reference(swift, true)

runner_group = project.main_group.find_subpath('Runner', false)
unless runner_group.files.any? { |f| f.path == 'Runner.entitlements' }
  runner_group.new_reference('Runner.entitlements')
end

# --- build settings -------------------------------------------------------
ext.build_configurations.each do |c|
  # Same Flutter xcconfig as Runner, so FLUTTER_BUILD_NAME / NUMBER version the extension too.
  rc = runner.build_configuration_list[c.name]
  c.base_configuration_reference = rc.base_configuration_reference if rc
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE_ID
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = "#{NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['CODE_SIGN_ENTITLEMENTS'] = "#{NAME}/#{NAME}.entitlements"
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = DEPLOYMENT
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
  s['ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME'] = 'WidgetBackground'
  s['SWIFT_EMIT_LOC_STRINGS'] = 'YES'
  s['SWIFT_OPTIMIZATION_LEVEL'] = c.name == 'Debug' ? '-Onone' : '-O'
end

runner.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

# --- embed in Runner -------------------------------------------------------
runner.add_dependency(ext) unless runner.dependencies.any? { |d| d.target == ext }

embed = runner.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' }
unless embed
  embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
  embed.name = 'Embed Foundation Extensions'
  embed.symbol_dst_subfolder_spec = :plug_ins
  # Must run before Flutter's "Thin Binary" script, or Xcode reports a build cycle.
  thin = runner.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
  thin ? runner.build_phases.insert(thin, embed) : runner.build_phases << embed
  puts 'added Embed Foundation Extensions phase'
end
unless embed.files_references.include?(ext.product_reference)
  bf = embed.add_file_reference(ext.product_reference, true)
  bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

project.save
puts "#{NAME} wired into #{File.basename(PROJECT_PATH)}"
