require 'xcodeproj'
project_path = 'Symbiotic.xcodeproj'
project = Xcodeproj::Project.open(project_path)
target = project.targets.first
group = project.main_group.find_subpath('Symbiotic/Resources', true)

Dir.glob('Resources/*.usdz').each do |file|
  basename = File.basename(file)
  file_ref = group.new_file(basename)
  # file_ref.set_path(file) # Not needed if path is relative and correct
  target.resources_build_phase.add_file_reference(file_ref, true)
  puts "Added #{basename}"
end
project.save
