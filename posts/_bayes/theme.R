# Shared palette and ggplot2 theme for the Bayesian statistics series.
# Lifted from the setup chunk of posts/2026-07-the-normal-distribution/index.qmd
# (that post keeps its own copy). Source from a post's setup chunk:
#   source("../_bayes/theme.R")
# Note: freeze: auto does not track this file. After editing it, re-render
# every series post explicitly so its _freeze output picks up the change.

accent_blue <- "#2780e3"
accent_red  <- "#e15759"
text_grey   <- "#8a8f94"

theme_blog <- function(base_size = 13) {
  ggplot2::theme_minimal(base_size = base_size) +
    ggplot2::theme(
      text              = ggplot2::element_text(colour = text_grey),
      axis.text         = ggplot2::element_text(colour = text_grey),
      plot.title        = ggplot2::element_text(colour = text_grey, face = "bold", size = ggplot2::rel(0.95)),
      strip.text        = ggplot2::element_text(colour = text_grey, face = "bold"),
      panel.grid.minor  = ggplot2::element_blank(),
      panel.grid.major  = ggplot2::element_line(colour = "#8a8f9440"),
      plot.background   = ggplot2::element_rect(fill = "transparent", colour = NA),
      panel.background  = ggplot2::element_rect(fill = "transparent", colour = NA),
      legend.background = ggplot2::element_rect(fill = "transparent", colour = NA)
    )
}

ggplot2::theme_set(theme_blog())
