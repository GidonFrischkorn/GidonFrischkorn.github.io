# Shared infrastructure for the Bayesian statistics series

Quarto skips directories that start with `_`, so nothing here is rendered as a
page or appears in the blog listing, RSS feed, search index or sitemap. Files
are copied to `_site/` only when a post references them.

| File | Use |
|---|---|
| `bayes-lib.js` | Dependency-free ES module with the explorer math (odds, Beta, normal, logistic, normal-normal, Savage–Dickey, exact LOO for known σ, seeded RNG, Metropolis, leapfrog/HMC, chain summaries). |
| `bayes-lib.test.mjs` | `node posts/_bayes/bayes-lib.test.mjs`. Reference values come from R (the R expression is next to each assertion). Run it whenever the library changes. |
| `theme.R` | Palette (`accent_blue`, `accent_red`, `text_grey`) and `theme_blog()`, copied from the normal-distribution post. Calls `theme_set()`. |
| `explorer.css` | Transparent OJS input panel (light/dark), explorer boxes, and the teaching blocks (`.objectives`, `.check`, `.explorer-task`). |
| `_series-nav.qmd` | "The series" section, included at the end of every post. Replace a title with a link once its post is published. |
| `_under-the-hood.qmd` | Template for the collapsed "Under the hood" callout. Copy it into the post and fill it in; do not include it. |
| `_teaching-blocks.qmd` | Template for the teaching blocks: objectives div, `.check` (question + collapsed "Answer"), `.explorer-task` (predict, try, collapsed "What you should see"), and "What to take away". Copy, do not include. The audit script in the gitignored `local/` counts these blocks, so keep the markup exact. |

## Wiring a post

Front matter and setup, from a folder `posts/YYYY-MM-bayes-NN-<slug>/`:

````markdown
---
css: ../_bayes/explorer.css
---

```{r}
#| label: setup
#| code-summary: "Packages and plot theme"
library(ggplot2)
source("../_bayes/theme.R")
```

```{ojs}
//| echo: false
import {probToOdds, oddsToProb, bfFromSensSpec} from "../_bayes/bayes-lib.js"
```

{{< include ../_bayes/_series-nav.qmd >}}
````

## Verified in session 0 (2026-11-05, Quarto 1.10.18)

- **Relative OJS import works.** A throwaway post importing `../_bayes/bayes-lib.js`
  rendered with exit 0. Quarto copied the module to `_site/posts/_bayes/` and the
  browser computed the Lucerne values (0.0110988, 0.923077, BF 1.432000,
  0.137270), matching R. No fallback needed. `css: ../_bayes/explorer.css` and the
  `_series-nav.qmd` include also worked.
- **Put `//| echo: false` on the import cell.** Without it, the site-wide
  `code-fold` shows an empty "Show the R code" fold above the explorer.
- **Drafts render empty.** With the default `draft-mode: gone`, a post with
  `draft: true` renders to an empty `<html></html>` page, even when rendered on
  its own. To screenshot a draft explorer, render with `draft: false`
  temporarily (or `quarto preview`). Then set it back to `true` and re-render
  `blog.qmd` so the listing drops it.
- **Explorers need HTTP.** ES-module imports fail over `file://`. Serve `_site/`
  (`python3 -m http.server 8765 --bind 127.0.0.1`, sandbox off: local port
  binding is blocked inside it) and screenshot with headless Chrome
  (`--headless=new --virtual-time-budget=8000 --screenshot=…`).
- **`freeze: auto` does not track `theme.R`** (or any sourced file). After
  editing it, re-render each series post explicitly.
- **priorsense on a brmsfit works.** `powerscale_sensitivity(fit)` ran on a
  `brm(y ~ x)` fit (rstan backend; normal(0, 1) priors on Intercept and b,
  exponential(1) on sigma; n = 40; 0 divergences; Rhat 1.00, ESS > 2,400). It
  flagged nothing: prior sensitivity 0.014–0.021, likelihood 0.084–0.135
  (cjs_dist). With a conflicting prior normal(−2, 0.1) on b, it flagged `b_x`
  as "potential prior-likelihood conflict" (prior 0.246, likelihood 0.197).
  `update()` with changed priors recompiles the model.

## Installed versions (checked 2026-11-05, R 4.6.1)

| Package | Version |
|---|---|
| BayesFactor | 0.9.12.4.8 |
| bayestestR | 0.20.0 |
| bmm | 1.4.1 |
| bridgesampling | 1.2.1 |
| brms | 2.23.0 |
| easystats | 0.7.6 |
| insight | 1.6.0 |
| loo | 2.10.1 |
| parameters | 0.30.0 |
| priorsense | 1.4.0 |
| report | 0.6.4 |
| see | 0.15.0 |
| tidybayes | 3.0.7 |

All of them are installed; nothing is missing. Also present: rstan 2.32.7,
cmdstanr 0.9.0, posterior 1.7.0, ggplot2 4.0.3, svglite 2.2.2. CI installs none
of these, so every post with model fits must commit its `_freeze/` output.
