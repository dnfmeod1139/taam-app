# ═══════════════════════════════════════════════════════════════
# iOS — TaamPayNavPlugin.swift 를 App 타깃(Compile Sources)에 넣는다
#
#   ios_paynav.py 가 파일을 ios/App/App/ 에 복사한 뒤 돈다. 파일만 있고 타깃에 안 들어가면
#   빌드는 멀쩡히 끝나는데 NSClassFromString("TaamPayNavPlugin") 이 nil 이라 플러그인이
#   조용히 빠진다 — 그래서 결과를 다시 열어 확인하고, 없으면 실패로 끝낸다.
#   여러 번 돌려도 같은 결과(멱등).
#
# 사용: ruby scripts/ios_paynav_xcodeproj.rb   (저장소 루트 · gem xcodeproj 필요)
# ═══════════════════════════════════════════════════════════════
require 'xcodeproj'

root = ENV['TAAM_ROOT'] || '.'
proj_path = File.join(root, 'ios/App/App.xcodeproj')
fname = 'TaamPayNavPlugin.swift'

abort "❌ #{proj_path} 없음" unless File.directory?(proj_path)
abort "❌ ios/App/App/#{fname} 없음 — ios_paynav.py 가 먼저 돌아야 합니다" unless File.exist?(File.join(root, 'ios/App/App', fname))

proj = Xcodeproj::Project.open(proj_path)
target = proj.targets.find { |t| t.name == 'App' }
abort '❌ App 타깃을 찾지 못했습니다' unless target

group = proj.main_group.children.find { |g| g.isa == 'PBXGroup' && (g.path == 'App' || g.name == 'App') }
abort '❌ App 그룹을 찾지 못했습니다' unless group

ref = group.files.find { |f| f.path == fname }
if ref
  puts "ℹ️  파일 참조 — 이미 있음"
else
  ref = group.new_reference(fname)
  puts "✅ 파일 참조 추가: #{ref.real_path}"
end

if target.source_build_phase.files_references.include?(ref)
  puts 'ℹ️  Compile Sources — 이미 있음'
else
  target.source_build_phase.add_file_reference(ref, true)
  puts '✅ Compile Sources 에 추가'
end
proj.save

# 결과를 다시 열어 판정 — 선언이 아니라 결과를 본다
check = Xcodeproj::Project.open(proj_path)
t2 = check.targets.find { |t| t.name == 'App' }
srcs = t2.source_build_phase.files_references.compact.map { |f| f.path }
puts "==== App 타깃 Sources ====\n#{srcs.join("\n")}"
abort "❌ #{fname} 이 App 타깃 Sources 에 없습니다" unless srcs.include?(fname)
real = t2.source_build_phase.files_references.find { |f| f && f.path == fname }.real_path.to_s
abort "❌ 파일 경로가 어긋났습니다: #{real}" unless File.exist?(real)
puts "✅ #{fname} — App 타깃에 들어감 (#{real})"
