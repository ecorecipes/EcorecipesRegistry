#!/usr/bin/env julia
# Populate or refresh EcorecipesRegistry from sibling package Project.toml files.
# Usage:
#   julia +1.13 EcorecipesRegistry/scripts/sync_registry.jl [workspace_dir]

using TOML
using Pkg
using SHA

const REGISTRY_DIR = normpath(joinpath(@__DIR__, ".."))
const WORKSPACE_DIR = length(ARGS) >= 1 ? abspath(ARGS[1]) : normpath(joinpath(REGISTRY_DIR, ".."))
const REGISTRY_UUID = "7c4a91d2-5b8e-4e13-9f21-8a3c6d4e5019"
const REGISTRY_NAME = "EcorecipesRegistry"
const REGISTRY_REPO = "https://github.com/ecorecipes/EcorecipesRegistry.git"

function tree_sha_for_repo(repo_dir::String)
    # Prefer git HEAD tree hash when available and clean/committed; fallback to Pkg.GitTools.tree_hash
    if isdir(joinpath(repo_dir, ".git"))
        try
            sha = strip(read(pipeline(`git -C $repo_dir rev-parse "HEAD^{tree}"`; stderr=devnull), String))
            if length(sha) == 40 && all(c -> isxdigit(c), sha)
                return sha
            end
        catch
        end
    end
    return bytes2hex(Pkg.GitTools.tree_hash(repo_dir))
end

function collect_packages(workspace::String)
    pkgs = NamedTuple[]
    for entry in sort(readdir(workspace))
        dir = joinpath(workspace, entry)
        isdir(dir) || continue
        entry == REGISTRY_NAME && continue
        entry == "AcceleratedAdaptation.jl" && continue
        proj_path = joinpath(dir, "Project.toml")
        isfile(proj_path) || continue
        proj = TOML.parsefile(proj_path)
        (haskey(proj, "name") && haskey(proj, "uuid") && haskey(proj, "version")) || continue
        push!(pkgs, (
            dir = dir,
            repo_dir = entry,
            name = String(proj["name"]),
            uuid = String(proj["uuid"]),
            version = String(proj["version"]),
            deps = get(proj, "deps", Dict{String,Any}()),
            weakdeps = get(proj, "weakdeps", Dict{String,Any}()),
            compat = get(proj, "compat", Dict{String,Any}()),
        ))
    end
    return pkgs
end

function write_toml_sorted(path::String, d::AbstractDict)
    mkpath(dirname(path))
    open(path, "w") do io
        TOML.print(io, d; sorted=true)
    end
end

function encode_compat_value(vs::AbstractString)
    spec = Pkg.Versions.semver_spec(String(vs))
    ranges = [string(r) for r in spec.ranges]
    return length(ranges) == 1 ? ranges[1] : ranges
end

function check_json_compat(pkgs)
    offenders = String[]
    checked = 0
    for p in pkgs
        candidates = Tuple{String,AbstractDict}[
            ("$(p.repo_dir)/Project.toml", p.compat),
        ]
        val_proj_path = joinpath(p.dir, "validation", "Project.toml")
        if isfile(val_proj_path)
            val_proj = TOML.parsefile(val_proj_path)
            push!(candidates, ("$(p.repo_dir)/validation/Project.toml", get(val_proj, "compat", Dict{String,Any}())))
        end
        for (label, compat) in candidates
            haskey(compat, "JSON") || continue
            checked += 1
            raw_val = compat["JSON"]
            raw = raw_val isa AbstractVector ? join(string.(raw_val), ", ") : String(raw_val)
            ok = false
            try
                spec = Pkg.Versions.semver_spec(raw)
                ok = (v"0.21.4" ∈ spec) && (v"1.0.0" ∈ spec)
            catch
                ok = false
            end
            if !ok
                push!(offenders, "  - $(label): JSON = $(repr(raw)) (must support both JSON 0.21 and JSON 1.x, e.g. \"0.21, 1\")")
            end
        end
    end
    if !isempty(offenders)
        error(
            "JSON compat lint failed (every package declaring JSON compat must support both JSON 0.21 for Catlab/Compose co-resolution and JSON 1.x):\n" *
            join(offenders, "\n")
        )
    end
    return checked
end

function sync!()
    pkgs = collect_packages(WORKSPACE_DIR)
    isempty(pkgs) && error("No Julia packages found in $WORKSPACE_DIR")
    json_checked = check_json_compat(pkgs)

    reg_packages = Dict{String,Any}()
    for p in pkgs
        letter = uppercase(string(first(p.name)))
        rel_path = joinpath(letter, p.name)
        pkg_dir = joinpath(REGISTRY_DIR, rel_path)
        mkpath(pkg_dir)

        reg_packages[p.uuid] = Dict("name" => p.name, "path" => rel_path)

        # Package.toml
        pkg_toml = Dict(
            "name" => p.name,
            "uuid" => p.uuid,
            "repo" => "https://github.com/ecorecipes/$(p.repo_dir).git",
        )
        write_toml_sorted(joinpath(pkg_dir, "Package.toml"), pkg_toml)

        # Versions.toml (registered version string; pre-release -DEV stripped to major.minor.patch for valid registry release entry)
        vn = VersionNumber(p.version)
        reg_ver = isempty(vn.prerelease) ? p.version : "$(vn.major).$(vn.minor).$(vn.patch)"
        tsha = tree_sha_for_repo(p.dir)
        versions_toml = Dict(reg_ver => Dict("git-tree-sha1" => tsha))
        write_toml_sorted(joinpath(pkg_dir, "Versions.toml"), versions_toml)

        # Deps.toml (core deps)
        deps_toml = Dict{String,Any}()
        if !isempty(p.deps)
            deps_toml[reg_ver] = Dict{String,String}(string(k) => string(v) for (k, v) in p.deps)
        end
        if !isempty(deps_toml)
            write_toml_sorted(joinpath(pkg_dir, "Deps.toml"), deps_toml)
        else
            rm(joinpath(pkg_dir, "Deps.toml"); force=true)
        end

        # WeakDeps.toml (Julia 1.9+ registry format for package extensions)
        weakdeps_toml = Dict{String,Any}()
        if !isempty(p.weakdeps)
            weakdeps_toml[reg_ver] = Dict{String,String}(string(k) => string(v) for (k, v) in p.weakdeps)
        end
        if !isempty(weakdeps_toml)
            write_toml_sorted(joinpath(pkg_dir, "WeakDeps.toml"), weakdeps_toml)
        else
            rm(joinpath(pkg_dir, "WeakDeps.toml"); force=true)
        end

        # Compat.toml (julia + core deps) and WeakCompat.toml (weakdeps)
        core_compat = Dict{String,Any}()
        weak_compat = Dict{String,Any}()
        for (k, v) in p.compat
            ks = string(k)
            enc = encode_compat_value(string(v))
            if ks == "julia" || haskey(p.deps, ks)
                core_compat[ks] = enc
            elseif haskey(p.weakdeps, ks)
                weak_compat[ks] = enc
            end
        end
        if !isempty(core_compat)
            write_toml_sorted(joinpath(pkg_dir, "Compat.toml"), Dict(reg_ver => core_compat))
        else
            rm(joinpath(pkg_dir, "Compat.toml"); force=true)
        end
        if !isempty(weak_compat)
            write_toml_sorted(joinpath(pkg_dir, "WeakCompat.toml"), Dict(reg_ver => weak_compat))
        else
            rm(joinpath(pkg_dir, "WeakCompat.toml"); force=true)
        end
    end

    reg_toml = Dict(
        "name" => REGISTRY_NAME,
        "uuid" => REGISTRY_UUID,
        "repo" => REGISTRY_REPO,
        "description" => "Julia package registry for the github.com/ecorecipes ecological modeling, category theory, and decision analysis suite",
        "packages" => reg_packages,
    )
    write_toml_sorted(joinpath(REGISTRY_DIR, "Registry.toml"), reg_toml)

    # Validate registry parses cleanly with Julia's Pkg.Registry.RegistryInstance
    inst = Pkg.Registry.RegistryInstance(REGISTRY_DIR)
    @assert inst.name == REGISTRY_NAME
    @assert length(inst.pkgs) == length(pkgs)
    for (uuid, pkg_entry) in inst.pkgs
        info = Pkg.Registry.registry_info(inst, pkg_entry)
        @assert !isempty(info.version_info) "Empty version_info for $(pkg_entry.name)"
    end
    println("JSON compat lint passed ($(json_checked) Project.toml files with JSON compat verified for 0.21 and 1.x).")
    println("Synced and validated $(REGISTRY_NAME): $(length(pkgs)) packages indexed cleanly.")
end

sync!()
