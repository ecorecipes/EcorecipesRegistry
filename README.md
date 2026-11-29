# EcorecipesRegistry

Julia Pkg registry indexing the `github.com/ecorecipes` ecological modeling, quantitative genetics, spatial cellular automata, resilience, category-theory, and decision-analysis suite.

## Usage

Once published to GitHub:

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(url = "https://github.com/ecorecipes/EcorecipesRegistry.git"))
```

Or locally during development:

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(path = "/path/to/EcorecipesRegistry"))
```

## Refreshing entries

Run after bumping package versions or committing changes across sibling repositories:

```bash
julia +1.13 scripts/sync_registry.jl
```
