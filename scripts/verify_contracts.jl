using TOML

const CANONICAL_BASE = "https://t2lab-it.github.io/thermofluid-exercise-2026/"
# Independent of the manifest under test. A submission unit can own two pages.
const COURSE_UNITS = (
    "F00", "F01", "F02", "F03-F04", "N01", "N02", "N03", "N04", "N05-N06", "N07", "N08-N09",
)
const UNIT_BY_ID = Dict(id => unit for unit in COURSE_UNITS for id in split(unit, '-'))
const START_COMMAND = "julia --project=. scripts/course.jl start"
const INTRO_COMMANDS = Dict(
    "F00" => "julia --project=. scripts/course.jl preflight",
    "F01" => "git switch -c exercise/F01-first-pull-request",
)

function fail(message::AbstractString)
    println(stderr, "contract error: ", message)
    return false
end

function canonical_existing_path(path::AbstractString)
    try
        return realpath(path)
    catch error
        error isa Base.IOError || error isa SystemError || error isa ArgumentError || rethrow()
        return nothing
    end
end

function path_inside(root::AbstractString, relative::AbstractString)
    isabspath(relative) && return nothing
    canonical_root = canonical_existing_path(root)
    isnothing(canonical_root) && return nothing
    candidate = canonical_existing_path(normpath(joinpath(root, relative)))
    isnothing(candidate) && return nothing
    separator = string(Base.Filesystem.path_separator)
    root_prefix = canonical_root * (endswith(canonical_root, separator) ? "" : separator)
    candidate == canonical_root && return nothing
    startswith(candidate, root_prefix) || return nothing
    return candidate
end

function verify_contracts(contracts_path, public_root, student_root)
    parsed = try
        TOML.parsefile(contracts_path)
    catch error
        return fail("invalid or duplicate contract IDs: $(sprint(showerror, error))")
    end
    assignments = get(parsed, "assignments", nothing)
    assignments isa AbstractDict || return fail("missing [assignments] table")
    isempty(assignments) && return fail("no assignment IDs declared")

    missing_ids = sort!(collect(setdiff(keys(UNIT_BY_ID), keys(assignments))))
    unexpected_ids = sort!(collect(setdiff(keys(assignments), keys(UNIT_BY_ID))))
    ok = true
    if !isempty(missing_ids) || !isempty(unexpected_ids)
        ok &= fail(
            "assignment ID set mismatch: missing=" * join(missing_ids, ", ") *
            "; unexpected=" * join(unexpected_ids, ", "),
        )
    end

    required = ("site_path", "run_path", "start_command", "canonical_url")
    workflow_file = path_inside(public_root, joinpath("guides", "workflow.qmd"))
    if workflow_file === nothing || !isfile(workflow_file)
        ok &= fail("missing workflow page: guides/workflow.qmd")
    elseif !occursin("$START_COMMAND TASK_ID", read(workflow_file, String))
        ok &= fail("missing workflow start command template")
    end
    seen_run = Set{String}()
    seen_start = Dict{String,String}()

    for id in sort!(collect(keys(assignments)))
        haskey(UNIT_BY_ID, id) || continue
        unit = UNIT_BY_ID[id]
        entry = assignments[id]
        if !(entry isa AbstractDict) || !all(key -> get(entry, key, nothing) isa String, required)
            ok &= fail("missing fields for assignment ID $id")
            continue
        end
        site_path = entry["site_path"]
        run_path = entry["run_path"]
        command = entry["start_command"]
        canonical = entry["canonical_url"]
        lesson_path = joinpath("lessons", "$id.qmd")

        expected_command = get(INTRO_COMMANDS, id, "$START_COMMAND $unit")
        if command != expected_command
            kind = unit == id ? "start command" : "combined start command"
            ok &= fail("$kind mismatch for $id: expected $expected_command, got $command")
        end
        previous_unit = get!(seen_start, command, unit)
        if previous_unit != unit
            ok &= fail("duplicate start command for $unit and $previous_unit")
        end

        if site_path != "assignments/$id.qmd"
            ok &= fail("site path mismatch for $id: got $site_path")
        end
        expected = CANONICAL_BASE * "assignments/$id.html"
        if canonical != expected
            ok &= fail("canonical URL mismatch for $id: expected $expected, got $canonical")
        end
        if run_path in seen_run
            ok &= fail("duplicate IDs or paths at assignment ID $id")
        end
        push!(seen_run, run_path)

        site_file = path_inside(public_root, site_path)
        run_file = path_inside(student_root, run_path)
        lesson_file = path_inside(public_root, lesson_path)
        if run_file === nothing || !isfile(run_file)
            ok &= fail("missing run path for $id: $run_path")
        end
        if lesson_file === nothing || !isfile(lesson_file)
            ok &= fail("missing lesson path for $id: $lesson_path")
        end

        if site_file === nothing || !isfile(site_file)
            ok &= fail("missing site path for $id: $site_path")
        else
            page = read(site_file, String)
            occursin(run_path, page) ||
                (ok &= fail("site page run path mismatch for $id"))
            # F00/F01 are self-contained; later assignment pages delegate
            # to the shared start TASK_ID template in guides/workflow.qmd.
            if haskey(INTRO_COMMANDS, id)
                occursin(command, page) ||
                    (ok &= fail("site page start command mismatch for $id"))
            end
        end
    end
    return ok
end

function main(args=ARGS)
    length(args) == 3 || begin
        println(stderr, "usage: verify_contracts.jl CONTRACTS PUBLIC_ROOT STUDENT_ROOT")
        return 2
    end
    contracts, public_root, student_root = abspath.(args)
    isfile(contracts) || return (fail("missing contracts file: $contracts"); 1)
    isdir(public_root) || return (fail("missing public root: $public_root"); 1)
    isdir(student_root) || return (fail("missing student root: $student_root"); 1)
    verify_contracts(contracts, public_root, student_root) || return 1
    println("assignment contracts verified")
    return 0
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main())
end
