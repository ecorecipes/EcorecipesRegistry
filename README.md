# EcorecipesRegistry

Julia Pkg registry indexing the `github.com/ecorecipes` ecological modeling, quantitative genetics, spatial cellular automata, resilience, category-theory, INLA, and decision-analysis suite.

## Usage

Add the registry once in Julia:

```julia
using Pkg
Pkg.Registry.add(url = "https://github.com/ecorecipes/EcorecipesRegistry.git")
```

Then install any registered `ecorecipes` package by name (for example `Pkg.add("EffectivePopulationSize")` or `Pkg.add(["IntegratedNestedLaplaceApproximation", "INLACompatGPL"])`).

Or locally during development:

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(path = "/path/to/EcorecipesRegistry"))
```

## Refreshing entries

Run after bumping package versions or committing changes across sibling repositories. `sync_registry.jl` merges new versions into existing `Versions.toml`, `Deps.toml`, `WeakDeps.toml`, `Compat.toml`, and `WeakCompat.toml` files so older releases remain resolvable, and preserves packages not present in the local workspace unless `--prune` is passed:

```bash
# Sync all sibling packages in the parent workspace
julia +1.13 scripts/sync_registry.jl

# Sync specific packages only
julia +1.13 scripts/sync_registry.jl /path/to/repos --only=INLACompatGPL_jll.jl,INLACompatGPL.jl,IntegratedNestedLaplaceApproximation.jl
```
