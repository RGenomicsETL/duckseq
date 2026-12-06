#!/usr/bin/env Rscript
# Build the Pages site into _site, in the style of the DuckHTS project site:
# README.md is the landing page and each evidence report is one page, all
# rendered by litedown under one navigation header. Every page is self-contained
# (CSS is embedded) and every relative link is resolved or the build stops.
# Usage: Rscript scripts/build-site.R [output-dir]
# Set SKIP_PEAKWHERE_APP=1 to omit the app when its vendor files are not staged.

for (pkg in c("litedown", "xml2")) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    stop("Building the site requires ", pkg, call. = FALSE)
  }
}

args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args)) args[[1L]] else "_site"
repo_url <- "https://github.com/RGenomicsETL/duckseq"
site_url <- "https://rgenomicsetl.github.io/duckseq/"
with_app <- !identical(Sys.getenv("SKIP_PEAKWHERE_APP"), "1")

if (dir.exists(out) && length(list.files(out, all.files = TRUE, no.. = TRUE)) &&
    !file.exists(file.path(out, ".duckseq-site"))) {
  stop("Refusing to clear an unmarked, nonempty directory: ", out, call. = FALSE)
}
unlink(out, recursive = TRUE)
dir.create(out)
out <- normalizePath(out, mustWork = TRUE)
invisible(file.create(file.path(out, ".duckseq-site"), file.path(out, ".nojekyll")))

revision <- system2("git", c("rev-parse", "HEAD"), stdout = TRUE)
if (length(revision) != 1L || !grepl("^[0-9a-f]{40}$", revision)) {
  stop("Cannot identify the source revision for repository links", call. = FALSE)
}

# One page per source. route "" is the landing page.
pages <- data.frame(
  source = c("README.md", "demos/peakwhere/benchmarks/performance.md",
             "demos/aie/PRODUCT_REPORT.md", "demos/ldzip/REPORT.md",
             "demos/ldzip/REVIEW.md", "demos/ldzip/NATIVE_REPORT.md",
             "demos/duckvep/README.md"),
  route = c("", "peakwhere/performance/", "aie/", "ldzip/", "ldzip/review/", "ldzip/native/", "duckvep/"),
  title = c("duckseq", "peakwhere performance", "AIE: queryable alignment evidence on real PBMC inputs",
            "LDZip in DuckDB SQL", "LDZip performance review", "Native LD matrix measurements",
            "DuckVEP + DuckHTS SQL composition")
)

invisible(file.copy("site/assets", out, recursive = TRUE))
invisible(file.copy("LICENSE", out))
if (with_app) {
  app <- "demos/peakwhere"
  if (!dir.exists(file.path(app, "vendor"))) {
    stop("demos/peakwhere/vendor is missing; run npm run stage && npm run stage:peek && ",
         "npm run vendor there, or set SKIP_PEAKWHERE_APP=1", call. = FALSE)
  }
  dir.create(file.path(out, "peakwhere", "test"), recursive = TRUE)
  invisible(file.copy(file.path(app, c("index.html", "LICENSE", "src", "vendor", "examples", "man")),
                      file.path(out, "peakwhere"), recursive = TRUE))
  invisible(file.copy(file.path(app, "test", "fixtures"), file.path(out, "peakwhere", "test"),
                      recursive = TRUE))
}

css <- normalizePath("scripts/site/site.css", mustWork = TRUE)
header_template <- readLines("scripts/site/header.html", warn = FALSE, encoding = "UTF-8")

# Normalize a repository-relative path, resolving "." and "..".
repo_path <- function(path) {
  parts <- strsplit(path, "/", fixed = TRUE)[[1L]]
  kept <- character()
  for (part in parts) {
    if (part %in% c("", ".")) next
    if (part == "..") {
      if (!length(kept)) stop("Link leaves the repository: ", path, call. = FALSE)
      kept <- kept[-length(kept)]
    } else {
      kept <- c(kept, part)
    }
  }
  paste(kept, collapse = "/")
}

# Map one href found in `source` to its site or repository target.
resolve_href <- function(href, source, root) {
  if (startsWith(href, site_url)) {
    return(paste0(root, substring(href, nchar(site_url) + 1L)))
  }
  if (grepl("^([a-z]+:|#)", href)) {
    return(href)
  }
  if (startsWith(href, "/")) {
    stop(source, ": root-absolute link ", href, call. = FALSE)
  }
  fragment <- if (grepl("#", href, fixed = TRUE)) sub("^[^#]*", "", href) else ""
  path <- repo_path(file.path(dirname(source), sub("#.*$", "", href)))
  page <- match(path, pages$source)
  if (!is.na(page)) {
    return(paste0(root, pages$route[[page]], fragment))
  }
  if (startsWith(path, "site/assets/")) {
    return(paste0(root, substring(path, nchar("site/") + 1L)))
  }
  if (!file.exists(path)) {
    stop(source, ": link to a path not in the repository: ", href, call. = FALSE)
  }
  kind <- if (dir.exists(path)) "tree" else "blob"
  paste0(repo_url, "/", kind, "/", revision, "/", path, fragment)
}

render_page <- function(source, route, title) {
  root <- strrep("../", lengths(regmatches(route, gregexpr("/", route))))
  header <- tempfile(fileext = ".html")
  writeLines(gsub("ROOT", if (nzchar(root)) root else "./", header_template, fixed = TRUE), header)
  markdown <- readLines(source, warn = FALSE, encoding = "UTF-8")
  # The page title comes from the metadata. Drop the source's own title: a leading
  # setext heading (github_document writes one) and any "# " heading before the
  # first "## " section.
  if (length(markdown) >= 2L && grepl("^=+$", markdown[[2L]])) markdown <- markdown[-(1:2)]
  first_section <- c(grep("^## ", markdown), length(markdown) + 1L)[[1L]]
  titles <- grep("^# ", markdown)
  titles <- titles[titles < first_section]
  if (length(titles)) markdown <- markdown[-titles]
  metadata <- c(
    "---",
    paste0("title: \"", title, "\""),
    "output:",
    "  html:",
    "    options:",
    "      toc: true",
    "      js_highlight: false",
    "      embed_resources: [\"https\"]",
    "    meta:",
    paste0("      css: [\"@default\", \"@article\", \"@site\", \"", css, "\"]"),
    paste0("      include_before: \"", header, "\""),
    "---"
  )
  target <- paste0(out, "/", route, "index.html")
  dir.create(dirname(target), recursive = TRUE, showWarnings = FALSE)
  litedown::mark(text = c(metadata, markdown), output = target)
  unlink(header)

  html <- xml2::read_html(target)
  for (attr in c("href", "src")) {
    # The header's links are already site routes.
    nodes <- xml2::xml_find_all(html, sprintf("//*[@%s][not(ancestor::nav)][not(@class='skip')]", attr))
    for (node in nodes) {
      value <- xml2::xml_attr(node, attr)
      if (startsWith(value, "data:") || (attr == "href" && xml2::xml_name(node) == "link")) next
      xml2::xml_set_attr(node, attr, resolve_href(value, source, root))
    }
  }
  body <- xml2::xml_find_first(html, "//main")
  if (inherits(body, "xml_missing")) stop(source, ": litedown output has no <main>; needs litedown 1.0 or later", call. = FALSE)
  xml2::xml_set_attr(body, "id", "main")
  head <- xml2::xml_find_first(html, "//head")
  xml2::xml_add_child(head, "link", rel = "icon", type = "image/svg+xml", href = paste0(root, "assets/favicon.svg"))
  xml2::write_html(html, target)
  target
}

built <- mapply(render_page, pages$source, pages$route, pages$title)

# Checks carried over from the former check-site.mjs.
problems <- character()
fail <- function(...) problems <<- c(problems, paste0(...))
local_target <- function(page, href) {
  path <- sub("[#?].*$", "", href)
  target <- if (nzchar(path)) file.path(dirname(page), path) else page
  if (endsWith(path, "/") || dir.exists(target)) target <- file.path(target, "index.html")
  normalizePath(target, mustWork = FALSE)
}
for (page in built) {
  name <- sub(paste0(out, "/"), "", page, fixed = TRUE)
  html <- xml2::read_html(page)
  if (is.na(xml2::xml_attr(xml2::xml_find_first(html, "//html"), "lang"))) fail(name, ": <html> has no lang")
  if (!nzchar(xml2::xml_text(xml2::xml_find_first(html, "//title")))) fail(name, ": missing <title>")
  if (!length(xml2::xml_find_all(html, "//meta[@name='viewport']"))) fail(name, ": missing viewport meta")
  if (!length(xml2::xml_find_all(html, "//a[@class='skip']"))) fail(name, ": missing skip link")
  if (length(xml2::xml_find_all(html, "//h1")) != 1L) fail(name, ": expected exactly one <h1>")
  ids <- xml2::xml_attr(xml2::xml_find_all(html, "//*[@id]"), "id")
  if (anyDuplicated(ids)) fail(name, ": duplicate ids ", paste(unique(ids[duplicated(ids)]), collapse = ", "))
  for (img in xml2::xml_find_all(html, "//img")) {
    if (is.na(xml2::xml_attr(img, "alt"))) fail(name, ": <img> without alt")
  }
  for (table in xml2::xml_find_all(html, "//table")) {
    if (!length(xml2::xml_find_all(table, ".//th"))) fail(name, ": table without header cells")
  }
  for (node in xml2::xml_find_all(html, "//link[@href] | //script[@src] | //img[@src] | //iframe[@src]")) {
    ref <- xml2::xml_attr(node, if (xml2::xml_name(node) == "link") "href" else "src")
    if (grepl("^(https?:)?//", ref)) fail(name, ": external <", xml2::xml_name(node), "> ", ref)
    else if (!startsWith(ref, "data:") && !file.exists(local_target(page, ref))) fail(name, ": broken asset ", ref)
  }
  for (href in xml2::xml_attr(xml2::xml_find_all(html, "//a[@href]"), "href")) {
    if (grepl("^(https?:|mailto:)", href)) next
    if (startsWith(href, "/")) { fail(name, ": root-absolute link ", href); next }
    target <- local_target(page, href)
    if (!with_app && endsWith(target, "peakwhere/index.html")) next
    if (!file.exists(target)) { fail(name, ": broken link ", href); next }
    fragment <- if (grepl("#", href, fixed = TRUE)) sub("^[^#]*#", "", href) else ""
    if (nzchar(fragment) && endsWith(target, ".html")) {
      target_ids <- xml2::xml_attr(xml2::xml_find_all(xml2::read_html(target), "//*[@id]"), "id")
      if (!URLdecode(fragment) %in% target_ids) fail(name, ": no #", fragment, " in ", target)
    }
  }
}
# Content checks on the landing page, as before: required caveats, no overclaims.
landing <- xml2::xml_text(xml2::read_html(built[[1L]]))
for (pattern in c("faster than (everything|all)", "\\buniversal(ly)?\\b", "outperforms? (LDZip|Gravlax)")) {
  if (grepl(pattern, landing, ignore.case = TRUE, perl = TRUE)) fail("index.html: overclaiming phrase ", pattern)
}
for (phrase in c("Not established", "not an equal-output speedup", "where the original still wins")) {
  if (!grepl(phrase, landing, ignore.case = TRUE, fixed = FALSE)) fail("index.html: expected text \"", phrase, "\"")
}
site_css <- paste(readLines(css), collapse = "\n")
if (!grepl("prefers-reduced-motion", site_css) || !grepl(":focus-visible", site_css)) {
  fail("site.css: needs prefers-reduced-motion and :focus-visible rules")
}
if (length(problems)) {
  stop("Site check failed (", length(problems), "):\n- ", paste(problems, collapse = "\n- "), call. = FALSE)
}
message("Site written to ", out, ": ", length(built), " pages checked")
