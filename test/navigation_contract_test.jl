using Test
using TOML

const NAVIGATION_SITE_ROOT = normpath(joinpath(@__DIR__, ".."))
isdefined(@__MODULE__, :qmd_link_targets) ||
    include(joinpath(@__DIR__, "support", "qmd_contracts.jl"))

function index_targets(relative)
    return [resolve_qmd_target(relative, target)
            for target in qmd_link_targets(read(joinpath(NAVIGATION_SITE_ROOT, relative), String))]
end

@testset "student environment guide connects preparation and restoration" begin
    guide = joinpath(NAVIGATION_SITE_ROOT, "guides", "julia-environment.qmd")
    restoration = joinpath(NAVIGATION_SITE_ROOT, "assignments", "F00.qmd")
    restoration_source = read(restoration, String)
    restoration_section = match(r"(?ms)^## [^\n]*\{#julia環境を復元する\}\s*\n(.*?)(?=^## |\z)", restoration_source)
    for relative in ("guides/index.qmd", "setup/julia.qmd", "assignments/F00.qmd",
                     "guides/workflow.qmd", "guides/commands.qmd", "guides/troubleshooting.qmd")
        path = joinpath(NAVIGATION_SITE_ROOT, relative)
        source = read(path, String)
        if path == restoration
            source = isnothing(restoration_section) ? "" : restoration_section.captures[1]
        end
        @test guide in resolve_qmd_target.(Ref(path), qmd_link_targets(source))
    end
    source = read(guide, String)
    for anchor in ("environment-files", "select-environment", "restore-environment", "environment-failures")
        @test occursin(Regex("(?m)^## [^\\n]*\\{#" * anchor * "\\}"), source)
    end
    links = [m.captures[1] for m in eachmatch(r"(?<!!)\[[^\]]+\]\(([^)\s]+\.qmd#[^)\s]+)\)", source)]
    @test any(links) do link
        target, fragment = split(link, '#'; limit=2)
        resolve_qmd_target(guide, target) == restoration &&
            fragment == "julia環境を復元する" &&
            occursin("{#" * fragment * "}", restoration_source)
    end
end

@testset "optional Git materials retain their routes and order" begin
    expected = ["advanced/git-tips.qmd", "advanced/git-stash.qmd", "advanced/git-worktree.qmd"]
    index_hrefs = index_targets("advanced/index.qmd")
    @test filter(href -> href in expected, index_hrefs) == expected
    commands = joinpath(NAVIGATION_SITE_ROOT, "guides", "commands.qmd")
    @test joinpath(NAVIGATION_SITE_ROOT, first(expected)) in
          resolve_qmd_target.(Ref(commands), qmd_link_targets(read(commands, String)))

    for relative in expected[1:2]
        path = joinpath(NAVIGATION_SITE_ROOT, relative)
        source = read(path, String)
        @test occursin(r"(?m)^sidebar: advanced$", split(source, "---"; limit=3)[2])
        targets = resolve_qmd_target.(Ref(path), qmd_link_targets(source))
        @test joinpath(NAVIGATION_SITE_ROOT, "guides", "workflow.qmd") in targets
        @test joinpath(NAVIGATION_SITE_ROOT, "advanced", "git-worktree.qmd") in targets
        other = relative == first(expected) ? expected[2] : expected[1]
        @test joinpath(NAVIGATION_SITE_ROOT, other) in targets
    end
end

@testset "Quarto navigation and the offline audit cover the same public pages" begin
    check = joinpath(@__DIR__, "navigation_config_test.py")
    @test success(`python3 $check --pages $PUBLISHED_QMD`)
end

@testset "course map and indexes follow the assignment contracts" begin
    home = read(joinpath(NAVIGATION_SITE_ROOT, "index.qmd"), String)
    course_map = match(r"(?ms)^::: \{\.course-map\}\s*\n(.*?)^:::\s*$", home)
    map_hrefs = qmd_link_targets(course_map[1])
    for kind in ("lessons", "assignments")
        expected = ["$kind/$id.qmd" for id in COURSE_IDS]
        @test filter(startswith("$kind/"), map_hrefs) == (kind == "lessons" ? expected :
            vcat(expected, fill("assignments/final-project.qmd", 4)))
        index = index_targets("$kind/index.qmd")
        if kind == "assignments"
            push!(expected, "assignments/final-project.qmd")
        end
        @test filter(startswith("$kind/"), index) == expected
    end
end

@testset "project choices match the launch catalog and free proposal" begin
    catalog = TOML.parsefile(joinpath(NAVIGATION_SITE_ROOT, "launch-kits", "catalog.toml"))
    topics = [theme["public_page"] for theme in values(catalog["themes"])]
    @test length(topics) == length(unique(topics)) == 12
    push!(topics, "projects/final-project-topics/open-proposal.qmd")
    hub = index_targets("assignments/final-project.qmd")
    @test Set(filter(startswith("projects/final-project-topics/"), hub)) == Set(topics)
    directory = joinpath(NAVIGATION_SITE_ROOT, "projects", "final-project-topics")
    @test sort(topics) == filter(startswith("projects/final-project-topics/"), PUBLISHED_QMD)
    @test occursin(r"(?m)^sidebar:\s*final-project-topics\s*$", read(joinpath(directory, "_metadata.yml"), String))
end

@testset "navigation loads and responds to pointer and keyboard input" begin
    script = joinpath(@__DIR__, "navigation_behavior_test.js")
    navigation = joinpath(NAVIGATION_SITE_ROOT, "assets", "navigation.js")
    @test success(`quarto run $script $navigation`)
end

@testset "optional worktree comparison is reachable from the shared workflow" begin
    tutorial = joinpath(NAVIGATION_SITE_ROOT, "advanced", "git-worktree.qmd")
    for relative in ("advanced/index.qmd", "guides/workflow.qmd")
        path = joinpath(NAVIGATION_SITE_ROOT, relative)
        source = read(path, String)
        if relative == "guides/workflow.qmd"
            section = match(r"(?ms)^## [^\n]*\{#exercise-work\}\s*\n(.*?)(?=^## |\z)", source)
            source = isnothing(section) ? "" : section.captures[1]
        end
        targets = qmd_link_targets(source)
        @test tutorial in resolve_qmd_target.(Ref(path), targets)
    end
    source = read(tutorial, String)
    targets = resolve_qmd_target.(Ref(tutorial), qmd_link_targets(source))
    for relative in ("guides/workflow.qmd", "guides/testing.qmd", "assignments/N01.qmd", "assignments/F00.qmd")
        @test joinpath(NAVIGATION_SITE_ROOT, relative) in targets
    end
end

@testset "assignment instructions link to the shared workflow" begin
    workflow = normpath(joinpath(NAVIGATION_SITE_ROOT, "guides", "workflow.qmd"))
    for id in COURSE_IDS
        id == "F00" && continue
        path = joinpath(NAVIGATION_SITE_ROOT, "assignments", "$id.qmd")
        targets = qmd_link_targets(read(path, String))
        @test any(target -> normpath(resolve_qmd_target(path, target)) == workflow, targets)
    end
end

@testset "N07 refreshes prior source provenance before progress tests" begin
    workflow=read(joinpath(NAVIGATION_SITE_ROOT,"guides","workflow.qmd"),String)
    section=split(workflow,"{#n07-stages}";limit=2)[2]
    regression=findfirst("julia --project=. exercises/N05-N06_common_package_2d_advection/N05.jl verify",section)
    pkg=findfirst("using Pkg; Pkg.test()",section)
    @test !isnothing(pkg) && !isnothing(regression) && first(regression)<first(pkg)
end

@testset "F03 and F04 retain the combined submission navigation contract" begin
    @test COURSE_ASSIGNMENTS["F03"]["run_path"] == "exercises/F03-F04_vector_calculus/F03.jl"
    @test COURSE_ASSIGNMENTS["F04"]["run_path"] == "exercises/F03-F04_vector_calculus/run.jl"

    for (directory, id, paired_id) in (
        ("lessons", "F03", "F04"),
        ("assignments", "F03", "F04"),
        ("lessons", "F04", "F03"),
        ("assignments", "F04", "F03"),
    )
        source = read(joinpath(NAVIGATION_SITE_ROOT, directory, "$id.qmd"), String)
        if directory == "assignments"
            @test occursin("提出単位: `F03-F04`", source)
        end
        @test occursin("$paired_id.qmd", source)
    end

    # F03の到達点は課題ページに集約し，授業ページから参照する．
    assignment_path = joinpath(NAVIGATION_SITE_ROOT, "assignments", "F03.qmd")
    assignment = read(assignment_path, String)
    for name in ("forward_difference", "backward_difference", "centered_difference")
        @test occursin(name, assignment)
    end
    @test all(fragment -> occursin(fragment, assignment), ("二次関数", "三つの差分", "必須"))
    @test occursin("一つのbranchを，第5回の完了まで使います", assignment)
    @test occursin("PRの確認・mergeはF04の完了条件を満たしてから行います", assignment)
    lesson_path = joinpath(NAVIGATION_SITE_ROOT, "lessons", "F03.qmd")
    @test any(qmd_link_targets(read(lesson_path, String))) do target
        normpath(resolve_qmd_target(lesson_path, target)) == assignment_path
    end
end


@testset "N05 and N06 keep distinct content routes" begin
    for (id,entry,other) in (("N05","N05.jl","N06"),("N06","simulate.jl","N05"))
        @test COURSE_ASSIGNMENTS[id]["run_path"] == "exercises/N05-N06_common_package_2d_advection/$entry"
        for directory in ("lessons","assignments")
            source=read(joinpath(NAVIGATION_SITE_ROOT,directory,"$id.qmd"),String)
            @test "$other.qmd" in qmd_link_targets(source)
        end
    end
end

@testset "N08 and N09 keep independent classroom and final entry points" begin
    @test endswith(COURSE_ASSIGNMENTS["N08"]["run_path"],"simulate.jl")
    @test endswith(COURSE_ASSIGNMENTS["N09"]["run_path"],"run.jl")
    for id in ("N08","N09")
        page=read(joinpath(NAVIGATION_SITE_ROOT,"assignments",id*".qmd"),String)
        @test all(occursin(word,page) for word in ("N08-check","自作2群","公式12出力","LETUS","src/N08N09Elliptic.jl"))
    end
end

@testset "design materials are reachable between worktree and plotting" begin
    index = index_targets("advanced/index.qmd")
    @test sort([index; "advanced/index.qmd"]) == filter(startswith("advanced/"), PUBLISHED_QMD)
    start = findfirst(==("advanced/git-worktree.qmd"), index)
    @test index[start+1:start+4] == ["advanced/pseudocode.qmd", "advanced/test-design.qmd",
                                     "advanced/refactoring-design.qmd", "advanced/cairomakie.qmd"]
    page = joinpath(NAVIGATION_SITE_ROOT, "advanced", "pseudocode.qmd")
    source = read(page, String)
    @test occursin(r"(?m)^sidebar: advanced$", split(source, "---"; limit=3)[2])
    targets = resolve_qmd_target.(Ref(page), qmd_link_targets(source))
    for relative in ("lessons/N01.qmd", "assignments/N01.qmd", "guides/testing.qmd", "guides/ai-usage.qmd")
        @test joinpath(NAVIGATION_SITE_ROOT, relative) in targets
    end
    page = joinpath(NAVIGATION_SITE_ROOT, "advanced", "test-design.qmd")
    source = read(page, String)
    @test occursin(r"(?m)^sidebar: advanced$", split(source, "---"; limit=3)[2])
    @test occursin("](../lessons/F02.qmd#array-copy)", source)
    @test occursin("{#array-copy}", read(joinpath(NAVIGATION_SITE_ROOT, "lessons", "F02.qmd"), String))
    targets = resolve_qmd_target.(Ref(page), qmd_link_targets(source))
    for relative in ("lessons/F02.qmd", "lessons/N03.qmd", "lessons/F04.qmd",
                     "assignments/F02.qmd", "assignments/N03.qmd",
                     "guides/testing.qmd", "guides/ai-usage.qmd", "guides/workflow.qmd")
        @test joinpath(NAVIGATION_SITE_ROOT, relative) in targets
    end
    guide = joinpath(NAVIGATION_SITE_ROOT, "guides", "testing.qmd")
    @test page in resolve_qmd_target.(Ref(guide), qmd_link_targets(read(guide, String)))
end


@testset "N05 required and optional reading routes" begin
    routes = Dict(
        "lessons/N05.qmd" => [
            "../assignments/N05.qmd#discretization",
            "../assignments/N05.qmd#regression",
            "../advanced/refactoring-design.qmd#unit",
        ],
        "assignments/N05.qmd" => [
            "../lessons/N05.qmd#helper-roles",
            "../guides/workflow.qmd#n05-n06-stages",
            "../advanced/refactoring-design.qmd#questions",
        ],
        "advanced/refactoring-design.qmd" => [
            "../lessons/N05.qmd#package-layout",
            "../lessons/N05.qmd#boundary-example",
            "../assignments/N05.qmd#discretization",
        ],
    )
    for (relative, required) in routes
        page = joinpath(NAVIGATION_SITE_ROOT, relative)
        source = read(page, String)
        links = [m[1] for m in eachmatch(r"\]\(([^)\s]+)\)", source)]
        for route in required
            @test route in links
            file, anchor = split(route, '#'; limit=2)
            target = resolve_qmd_target(page, file)
            @test occursin("{#" * anchor * "}", read(target, String))
        end
    end
end

@testset "refactoring design page preserves local reference routes" begin
    # Explicitly inspect this file even before it is tracked by Git.
    page = joinpath(NAVIGATION_SITE_ROOT, "advanced", "refactoring-design.qmd")
    source = read(page, String)
    @test occursin(r"(?m)^sidebar: advanced$", split(source, "---"; limit=3)[2])
    # The article uses explicit anchors, so broken fragments are detectable
    # without coupling this check to Japanese headings or explanation text.
    for m in eachmatch(r"\]\(([^)\s]*)#([^)\s]+)\)", source)
        file, anchor = m.captures
        occursin("://", file) && continue
        target = isempty(file) ? page : resolve_qmd_target(page, file)
        @test occursin("{#" * anchor * "}", read(target, String))
    end
end

@testset "showcase links to the submission guide" begin
    for (page, target) in (
        ("assignments/final-project.qmd", "projects/showcase/index.qmd"),
        ("assignments/final-project.qmd", "assignments/project-showcase.qmd"),
        ("projects/showcase/index.qmd", "assignments/project-showcase.qmd"),
    )
        source = joinpath(NAVIGATION_SITE_ROOT, page)
        targets = normpath.(resolve_qmd_target.(Ref(source), qmd_link_targets(read(source, String))))
        @test joinpath(NAVIGATION_SITE_ROOT, target) in targets
    end
end
