#!/usr/bin/env Rscript
# scripts/update_publications.R
#
# Two modes:
#
#   Rscript scripts/update_publications.R                  metrics only (default)
#   Rscript scripts/update_publications.R --rebuild-list   metrics and both lists
#
# Metrics only (the monthly run) fetches citation metrics from OpenAlex and
# updates:
#   - the citations, h-index and i10-index figures in the figures row at the
#     top of publications.qmd (one list item per figure, see STAT_LABELS)
#   - citations, h-index and i10-index in the citation_stats block of
#     cv/data/publications.yml
# It leaves the lists and the two counts in that row alone and needs no Zotero
# key. A figure whose list item is missing or present twice stops the run
# before anything is written.
#
# --rebuild-list also fetches publications from Zotero "My Publications":
#   - journalArticle items → replaces "## Journal Articles" in publications.qmd
#   - preprint items       → replaces "## Preprints" section in publications.qmd
#   - the counts → the articles and preprints figures in the same row and
#     citation_stats$total_articles
# A rebuild replaces both sections with what Zotero holds: an entry kept by
# hand in publications.qmd (an article in press, a preprint that is not in
# "My Publications", a version newer than the one OSF reports) is gone
# afterwards. Run it only when "My Publications" is level with
# cv/data/publications.yml, and read the diff.
#
# What Zotero does not hold is completed from public sources, and a failed
# lookup leaves the Zotero value in place:
#   - CrossRef: volume, issue and pages of an article that was saved while it
#     was online first, and the full DOI behind a short DOI (10/abcde)
#   - OSF: the latest version and title of a preprint
# A preprint whose title matches a journal article is left out of the preprint
# list, so a published paper is not listed twice while both items are in
# "My Publications".
#
# Required environment variables:
#   ZOTERO_API_KEY  - Zotero personal API key (zotero.org/settings/keys);
#                     only for --rebuild-list
#   ZOTERO_USER_ID  - Zotero numeric user ID  (same page, default: 5084025)
#
# A preprint is listed with its year. A review status ("under review at ...")
# is never printed on the web page, whatever the Zotero item says.
#
# Required R packages: httr2, jsonlite (used by httr2::resp_body_json), stringr,
#                      stringi, purrr, yaml
#
# The script runs only when called with Rscript. source() loads the functions
# without contacting any service.

suppressPackageStartupMessages({
  library(httr2)
  library(stringr)
  library(purrr)
  library(yaml)
})

# --------------------------------------------------------------------------- #
# Configuration
# --------------------------------------------------------------------------- #

ZOTERO_API_KEY  <- Sys.getenv("ZOTERO_API_KEY")
ZOTERO_USER_ID  <- Sys.getenv("ZOTERO_USER_ID", unset = "5084025")
SELF_FAMILY     <- "Frischkorn"
PUBS_FILE         <- "publications.qmd"
CV_YAML_FILE      <- "cv/data/publications.yml"
CONTACT_EMAIL     <- "frischkorn@tutanota.com"
OPENALEX_AUTHOR   <- "A5032866465"
# CrossRef, doi.org and OSF are asked without a contact address
LOOKUP_USER_AGENT <- "PublicationsUpdater/1.0 (+https://www.gfrischkorn.org)"
# APA 7: a reference with more than 20 authors shows the first 19 and the last
MAX_AUTHORS       <- 20L

`%||%` <- function(x, y) if (!is.null(x) && length(x) > 0 && !identical(x, "")) x else y

# --------------------------------------------------------------------------- #
# Zotero API helpers
# --------------------------------------------------------------------------- #

add_query_params <- function(req, params) {
  if (length(params) == 0) return(req)
  do.call(req_url_query, c(list(req), params))
}

zotero_fetch <- function(path, query = list()) {
  req <- request(paste0("https://api.zotero.org", path)) |>
    req_headers(`Zotero-API-Key` = ZOTERO_API_KEY) |>
    req_error(is_error = \(r) FALSE)
  req <- add_query_params(req, query)
  resp <- req_perform(req)

  if (resp_status(resp) != 200) {
    stop("Zotero API error: HTTP ", resp_status(resp), " at ", path)
  }

  total_header <- tryCatch(resp_header(resp, "Total-Results"), error = \(e) NA)
  list(
    body  = resp_body_json(resp),
    total = if (!is.na(total_header) && !is.null(total_header))
              as.integer(total_header)
            else
              NA_integer_
  )
}

fetch_all_items <- function(path, extra_query = list()) {
  all_items <- list()
  start     <- 0L
  total     <- Inf

  while (start < total) {
    query  <- c(extra_query, list(format = "json", limit = 100L, start = start))
    result <- zotero_fetch(path, query)
    items  <- result$body

    if (!is.na(result$total)) total <- result$total
    all_items <- c(all_items, items)
    start <- start + length(items)
    if (length(items) == 0) break
  }

  all_items
}

# --------------------------------------------------------------------------- #
# Fetch items from Zotero "My Publications"
# --------------------------------------------------------------------------- #

fetch_my_publications <- function(user_id, item_type) {
  message("Fetching ", item_type, " from My Publications ...")
  path  <- paste0("/users/", user_id, "/publications/items")
  items <- fetch_all_items(path, list(itemType = item_type))
  message("  Found ", length(items), " ", item_type, " items")
  items
}

# --------------------------------------------------------------------------- #
# Public lookups (CrossRef, doi.org, OSF)
# --------------------------------------------------------------------------- #

# Returns the parsed JSON body, or NULL when the request fails for any reason.
fetch_json <- function(url) {
  resp <- tryCatch(
    request(url) |>
      req_headers(`User-Agent` = LOOKUP_USER_AGENT) |>
      req_timeout(30) |>
      req_retry(max_tries = 4) |>   # 429 and 503 are retried with a pause
      req_error(is_error = \(r) FALSE) |>
      req_perform(),
    error = \(e) NULL
  )
  if (is.null(resp) || resp_status(resp) != 200) return(NULL)
  tryCatch(resp_body_json(resp), error = \(e) NULL)
}

is_short_doi <- function(doi) str_detect(doi, "^10/")

# A short DOI (10/abcde) is an alias in the handle system; CrossRef knows only
# the full DOI.
resolve_short_doi <- function(doi) {
  if (!is_short_doi(doi)) return(doi)
  data <- fetch_json(paste0("https://doi.org/api/handles/", doi))
  for (v in data[["values"]] %||% list()) {
    if (identical(v[["type"]], "HS_ALIAS")) return(tolower(v[["data"]][["value"]]))
  }
  message("  Short DOI not resolved: ", doi)
  doi
}

crossref_lookup <- function(doi) {
  data <- fetch_json(paste0("https://api.crossref.org/works/", utils::URLencode(doi)))
  if (is.null(data[["message"]])) message("  CrossRef has no record for: ", doi)
  data[["message"]]
}

# The five-character OSF id in a preprint URL or DOI, without the version.
osf_guid <- function(...) {
  m <- str_match(
    paste(..., sep = " "),
    "(?:osf\\.io|psyarxiv\\.com)/(?:preprints/[a-z]+/)?([a-z0-9]{5})(?:_v\\d+)?(?![a-z0-9])"
  )
  if (is.na(m[1, 2])) NULL else m[1, 2]
}

# Asking for the bare id returns the latest version.
osf_latest <- function(guid) {
  data  <- fetch_json(paste0("https://api.osf.io/v2/preprints/", guid, "/"))
  attrs <- data[["data"]][["attributes"]]
  if (is.null(attrs)) {
    message("  OSF has no record for: ", guid)
    return(NULL)
  }
  list(
    title = str_squish(attrs[["title"]] %||% ""),
    url   = paste0("https://osf.io/", guid, "_v", attrs[["version"]] %||% 1L)
  )
}

# --------------------------------------------------------------------------- #
# Text helpers
# --------------------------------------------------------------------------- #

# Zotero imports from PsycINFO can carry a placeholder in the pages field.
clean_pages <- function(pages) {
  pages <- str_trim(pages %||% "")
  if (str_detect(pages, regex("no pagination", ignore_case = TRUE))) return("")
  str_replace_all(pages, "\\s*[-\u2013]+\\s*", "\u2013")
}

# A title that already ends in a full stop, question mark or exclamation mark
# gets no second full stop.
title_sentence <- function(title) {
  title <- str_replace(str_squish(title %||% ""), "\\.+$", "")
  if (str_detect(title, "[?!]$")) title else paste0(title, ".")
}

# Key for comparing titles across a preprint and its journal version.
title_key <- function(title) {
  stringi::stri_trans_general(title %||% "", "NFKC; Latin-ASCII; Lower") |>
    str_replace_all("[^a-z0-9]+", " ") |>
    str_squish()
}

# --------------------------------------------------------------------------- #
# Author formatting
# --------------------------------------------------------------------------- #

format_initials <- function(given) {
  parts <- str_split(str_trim(given), "\\s+")[[1]]
  map_chr(parts, function(p) {
    if (str_detect(p, "^[[:alpha:]]\\.")) return(p)
    subparts <- str_split(p, "-")[[1]]
    paste(paste0(str_sub(subparts, 1, 1), "."), collapse = "-")
  }) |>
    paste(collapse = " ")
}

format_one_creator <- function(creator) {
  family   <- str_trim(creator$lastName  %||% "")
  given    <- str_trim(creator$firstName %||% "")
  if (nchar(family) == 0) return(given)
  initials <- if (nchar(given) > 0) format_initials(given) else ""
  name     <- if (nchar(initials) > 0) paste0(family, ", ", initials) else family
  if (str_detect(family, fixed(SELF_FAMILY))) paste0("**", name, "**") else name
}

format_authors <- function(creators) {
  authors   <- keep(creators, \(c) (c$creatorType %||% "") == "author")
  if (length(authors) == 0) return("")
  formatted <- map_chr(authors, format_one_creator)
  n <- length(formatted)
  if (n == 1) return(formatted)
  if (n == 2) return(paste(formatted[1], "&", formatted[2]))
  if (n <= MAX_AUTHORS) {
    return(paste0(paste(formatted[-n], collapse = ", "), ", & ", formatted[n]))
  }

  # More than 20 authors: the first 19, an ellipsis, the last. The site owner
  # stays visible when the ellipsis would hide him.
  shown <- seq_len(MAX_AUTHORS - 1L)
  self  <- which(str_detect(formatted, fixed("**")))
  self  <- self[!self %in% c(shown, n)]
  middle <- if (length(self) > 0) paste0(formatted[self[1]], ", \u2026 ") else ""
  paste0(paste(formatted[shown], collapse = ", "), ", \u2026 ", middle, formatted[n])
}

# --------------------------------------------------------------------------- #
# Year extraction
# --------------------------------------------------------------------------- #

get_year <- function(item_data) {
  date_str <- str_trim(item_data$date %||% "")
  m <- str_match(date_str, "(\\d{4})")
  if (is.na(m[1, 2])) return(NA_integer_)
  as.integer(m[1, 2])
}

# --------------------------------------------------------------------------- #
# Citation formatting — journal articles (APA)
# --------------------------------------------------------------------------- #

format_article_citation <- function(item) {
  d    <- item$data
  year <- get_year(d)

  if (is.na(year)) {
    message("  Skipping article with no year: ", d$title %||% "(no title)")
    return(NULL)
  }

  authors <- format_authors(d$creators %||% list())
  title   <- str_trim(d$title             %||% "")
  journal <- str_trim(d$publicationTitle  %||% "")
  volume  <- str_trim(d$volume            %||% "")
  issue   <- str_trim(d$issue             %||% "")
  pages   <- clean_pages(d$pages)
  doi     <- str_trim(d$DOI               %||% "")
  doi     <- str_replace(doi, "^https?://doi\\.org/", "")
  doi     <- resolve_short_doi(doi)

  # An article saved while it was online first has no volume or pages in
  # Zotero. CrossRef fills the gaps; a value that Zotero holds is kept.
  if (nchar(doi) > 0 && !is_short_doi(doi) && (nchar(volume) == 0 || nchar(pages) == 0)) {
    cr <- crossref_lookup(doi)
    if (!is.null(cr)) {
      # [[ ]] and not $: `cr$issue` would partially match the field `issued`
      # of a record that has no issue.
      if (nchar(volume) == 0) {
        volume <- str_trim(cr[["volume"]] %||% "")
        if (nchar(issue) == 0) issue <- str_trim(cr[["issue"]] %||% "")
      }
      if (nchar(pages) == 0) pages <- clean_pages(cr[["page"]] %||% cr[["article-number"]])
    }
  }

  vol_str <- if (nchar(volume) > 0) {
    if (nchar(issue) > 0) paste0("*", volume, "*", "(", issue, ")")
    else                  paste0("*", volume, "*")
  } else ""

  loc_str      <- paste(Filter(nchar, c(vol_str, pages)), collapse = ", ")
  journal_part <- if (nchar(journal) > 0) {
    base <- paste0("*", journal, "*")
    if (nchar(loc_str) > 0) paste0(base, ", ", loc_str, ".") else paste0(base, ".")
  } else ""

  doi_part <- if (nchar(doi) > 0) paste0(" <https://doi.org/", doi, ">") else ""
  text     <- paste0(authors, " (", year, "). ", title_sentence(title), " ", journal_part, doi_part)

  list(year = year, text = text, title = title)
}

# --------------------------------------------------------------------------- #
# Citation formatting — preprints
# --------------------------------------------------------------------------- #

format_preprint_citation <- function(item) {
  d       <- item$data
  year    <- get_year(d)
  authors <- format_authors(d$creators %||% list())
  title   <- str_trim(d$title %||% "")

  url <- str_trim(d$url %||% "")
  doi <- str_trim(d$DOI %||% "")
  doi <- str_replace(doi, "^https?://doi\\.org/", "")

  preprint_url <- if (nchar(url) > 0) {
    url
  } else if (nchar(doi) > 0) {
    paste0("https://doi.org/", doi)
  } else {
    NULL
  }

  # A newer version on OSF replaces the link, and the title when it changed.
  guid <- osf_guid(url, doi)
  if (!is.null(guid)) {
    latest <- osf_latest(guid)
    if (!is.null(latest)) {
      preprint_url <- latest$url
      if (nchar(latest$title) > 0) title <- latest$title
    }
  }

  # The year and never a review status: nothing about a submission is shown
  # on the web page before a final decision.
  year_part <- if (is.na(year)) "no date" else as.character(year)

  url_part <- if (!is.null(preprint_url))
    paste0(" \\[[preprint](", preprint_url, ")\\]")
  else
    ""

  text <- paste0(authors, " (", year_part, "). ", title_sentence(title), url_part)
  list(year = year %||% 0L, text = text, title = title)
}

# --------------------------------------------------------------------------- #
# Section builders
# --------------------------------------------------------------------------- #

build_articles_section <- function(citations) {
  first_word <- map_chr(citations, \(c) str_extract(c$text, "[[:alpha:]]+"))
  citations  <- citations[order(-map_int(citations, "year"), first_word)]

  years   <- unique(map_int(citations, "year"))
  total   <- length(citations)
  counter <- total

  lines <- c("## Journal Articles", "")

  for (yr in years) {
    yr_cits   <- keep(citations, \(c) c$year == yr)
    start_num <- counter

    lines <- c(lines, paste0("### ", yr), "")
    lines <- c(lines, paste0('<ol reversed start="', start_num, '">'), "")

    for (cit in yr_cits) {
      lines   <- c(lines, "<li>", "", cit$text, "", "</li>")
      counter <- counter - 1L
    }

    lines <- c(lines, "</ol>", "")
  }

  list(lines = lines, total = total)
}

build_preprints_section <- function(citations) {
  first_word <- map_chr(citations, \(c) str_extract(c$text, "[[:alpha:]]+"))
  citations  <- citations[order(-map_int(citations, "year"), first_word)]

  total <- length(citations)
  lines <- c("## Preprints & Papers in preparation", "")
  lines <- c(lines, paste0('<ol reversed start="', total, '">'), "")

  for (cit in citations) {
    lines <- c(lines, "<li>", "", cit$text, "", "</li>")
  }

  lines <- c(lines, "</ol>", "")
  list(lines = lines, total = total)
}

# --------------------------------------------------------------------------- #
# Section replacement in publications.qmd
# --------------------------------------------------------------------------- #

replace_section <- function(new_lines, section_header, filepath = PUBS_FILE) {
  if (!file.exists(filepath)) stop("Cannot find file: ", filepath)

  content   <- readLines(filepath, warn = FALSE)
  h2_idxs   <- which(str_detect(content, "^## "))
  start_idx <- which(content == section_header)

  if (length(start_idx) == 0)
    stop("Could not find '", section_header, "' in ", filepath)
  start_idx <- start_idx[1]

  later_h2 <- h2_idxs[h2_idxs > start_idx]
  end_idx  <- if (length(later_h2) > 0) min(later_h2) - 1 else length(content)

  writeLines(
    c(content[seq_len(start_idx - 1)],
      new_lines,
      content[seq(end_idx + 1, length(content))]),
    filepath
  )
  message("  Written '", section_header, "' to ", filepath)
}

# --------------------------------------------------------------------------- #
# OpenAlex citation metrics
# --------------------------------------------------------------------------- #

fetch_openalex_metrics <- function(author_id = OPENALEX_AUTHOR) {
  message("Fetching citation metrics from OpenAlex ...")
  resp <- tryCatch(
    request(paste0("https://api.openalex.org/authors/", author_id)) |>
      req_headers(
        `User-Agent` = paste0("PublicationsUpdater/1.0 (mailto:", CONTACT_EMAIL, ")")
      ) |>
      req_error(is_error = \(r) FALSE) |>
      req_perform(),
    error = \(e) { message("  OpenAlex error: ", conditionMessage(e)); NULL }
  )

  if (is.null(resp) || resp_status(resp) != 200) {
    message("  OpenAlex returned HTTP ", if (!is.null(resp)) resp_status(resp) else "error")
    return(NULL)
  }

  data <- resp_body_json(resp)
  list(
    total_citations = data$cited_by_count,
    h_index         = data$summary_stats$h_index,
    i10_index       = data$summary_stats$i10_index
  )
}

# --------------------------------------------------------------------------- #
# Update the figures row in publications.qmd
# --------------------------------------------------------------------------- #

# The row is a list with one item per figure: "- [number]{.gf-num} label".
# A figure is found by its label; the articles label may be followed by a note
# kept by hand ("(2 in press)"), which a rebuild drops with the old count.
STAT_LABELS <- c(
  citations = "citations (OpenAlex)",
  h_index   = "h-index",
  i10_index = "i10-index",
  articles  = "peer-reviewed articles",
  preprints = "preprints"
)
METRIC_STATS <- c("citations", "h_index", "i10_index")
COUNT_STATS  <- c("articles", "preprints")

stat_line <- function(value, label) paste0("- [", value, "]{.gf-num} ", label)

# Line number of each named figure. Stops unless every figure has exactly one
# list item, so a changed page layout fails the run and never leaves old
# figures on the page unnoticed.
find_stat_lines <- function(content, stats, filepath = PUBS_FILE) {
  lines <- map(stats, \(stat) {
    tail_pattern <- if (stat == "articles") "( .*)?$" else "$"
    which(str_detect(content, paste0(
      "^- \\[[^\\]]*\\]\\{\\.gf-num\\} ", str_escape(STAT_LABELS[[stat]]), tail_pattern
    )))
  })
  names(lines) <- stats
  n_found <- lengths(lines)
  if (any(n_found != 1)) {
    stop(
      "Figures row in ", filepath, ": expected one list item per figure, found ",
      paste0(names(n_found), " = ", n_found, collapse = ", "),
      ". Each item has the form '", stat_line("17", STAT_LABELS[["h_index"]]), "'."
    )
  }
  unlist(lines)
}

# Without the two totals (metrics-only run) the two counts are left as they
# are: the lists were not rebuilt, so the counts on the page still hold.
update_metrics_line <- function(metrics, total_articles = NULL, total_preprints = NULL,
                                filepath = PUBS_FILE) {
  content     <- readLines(filepath, warn = FALSE)
  with_counts <- !is.null(total_articles) && !is.null(total_preprints)
  stats       <- c(METRIC_STATS, if (with_counts) COUNT_STATS)
  lines       <- find_stat_lines(content, stats, filepath)

  citations_str <- if (metrics$total_citations >= 1000)
    paste0("> ", floor(metrics$total_citations / 100) * 100)
  else
    as.character(metrics$total_citations)

  values <- list(
    citations = citations_str,
    h_index   = metrics$h_index,
    i10_index = metrics$i10_index,
    articles  = total_articles,
    preprints = total_preprints
  )
  for (stat in stats) {
    content[lines[[stat]]] <- stat_line(values[[stat]], STAT_LABELS[[stat]])
  }

  writeLines(content, filepath)
  message("  Updated the figures row in ", filepath)
  invisible(TRUE)
}

# --------------------------------------------------------------------------- #
# Update citation_stats in cv/data/publications.yml
# --------------------------------------------------------------------------- #

update_cv_citation_stats <- function(metrics, total_articles = NULL, filepath = CV_YAML_FILE) {
  if (!file.exists(filepath)) {
    message("  CV YAML not found: ", filepath, " — skipping.")
    return(invisible(FALSE))
  }

  cv_data <- read_yaml(filepath)

  citations_str <- if (metrics$total_citations >= 1000)
    paste0("> ", floor(metrics$total_citations / 100) * 100, " (OpenAlex)")
  else
    paste0(metrics$total_citations, " (OpenAlex)")

  cv_data$citation_stats$total_citations <- citations_str
  cv_data$citation_stats$h_index         <- metrics$h_index
  cv_data$citation_stats$i10_index       <- metrics$i10_index
  if (!is.null(total_articles)) cv_data$citation_stats$total_articles <- total_articles

  write_yaml(cv_data, filepath)
  message("  Updated citation_stats in ", filepath)
  invisible(TRUE)
}

# --------------------------------------------------------------------------- #
# Main
# --------------------------------------------------------------------------- #

update_metrics <- function(total_articles = NULL, total_preprints = NULL) {
  metrics <- fetch_openalex_metrics()

  if (is.null(metrics)) {
    message("OpenAlex fetch failed — metrics not updated.")
    return(invisible(FALSE))
  }

  message(sprintf(
    "OpenAlex: citations %d | h-index %d | i10 %d",
    metrics$total_citations, metrics$h_index, metrics$i10_index
  ))
  update_metrics_line(metrics, total_articles, total_preprints)
  update_cv_citation_stats(metrics, total_articles)
  invisible(TRUE)
}

main <- function(rebuild_list = FALSE) {
  # Fail before any request or write if the page has lost a figure's list item.
  find_stat_lines(
    readLines(PUBS_FILE, warn = FALSE),
    c(METRIC_STATS, if (rebuild_list) COUNT_STATS)
  )

  if (!rebuild_list) {
    message("Metrics only: the publication lists are left as they are.")
    update_metrics()
    message("Done.")
    return(invisible(NULL))
  }

  if (nchar(ZOTERO_API_KEY) == 0) stop("ZOTERO_API_KEY environment variable is not set.")

  # --- 1. Journal articles ---
  article_items <- fetch_my_publications(ZOTERO_USER_ID, "journalArticle")
  article_cits  <- compact(map(article_items, format_article_citation))
  message("Formatted ", length(article_cits), " article citations")

  if (length(article_cits) == 0) stop("No article citations produced — aborting.")

  article_result <- build_articles_section(article_cits)
  total_articles <- article_result$total
  replace_section(article_result$lines, "## Journal Articles")

  # --- 2. Preprints ---
  preprint_items <- fetch_my_publications(ZOTERO_USER_ID, "preprint")
  preprint_cits  <- compact(map(preprint_items, format_preprint_citation))
  message("Formatted ", length(preprint_cits), " preprint citations")

  # A preprint that has appeared in a journal is listed as the article only.
  article_keys <- map_chr(article_cits, \(c) title_key(c$title))
  is_published <- map_lgl(preprint_cits, \(c) title_key(c$title) %in% article_keys)
  for (cit in preprint_cits[is_published]) {
    message("  Preprint left out, published as article: ", cit$title)
  }
  preprint_cits <- preprint_cits[!is_published]

  if (length(preprint_cits) > 0) {
    preprint_result <- build_preprints_section(preprint_cits)
    total_preprints <- preprint_result$total
    replace_section(preprint_result$lines, "## Preprints & Papers in preparation")
  } else {
    message("No preprints found — skipping preprints section update.")
    total_preprints <- 0L
  }

  # --- 3. Citation metrics ---
  update_metrics(total_articles, total_preprints)

  message("Done.")
}

# Rscript runs the update; source() only defines the functions.
if (sys.nframe() == 0L) {
  args    <- commandArgs(trailingOnly = TRUE)
  unknown <- setdiff(args, "--rebuild-list")
  if (length(unknown) > 0) stop("Unknown argument: ", paste(unknown, collapse = " "))
  main(rebuild_list = "--rebuild-list" %in% args)
}
