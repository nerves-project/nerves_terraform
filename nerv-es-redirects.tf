# SPDX-FileCopyrightText: None
#
# SPDX-License-Identifier: CC0-1.0
#
# nerv.es shortlinks: path -> target, as 301s. Paths have no trailing slash. Anything else goes to nerves-project.org.
locals {
  nerv_es_redirects = {
    "/desktop"  = "https://github.com/nerves-project/nerves_desktop"
    "/discord"  = "https://discord.gg/7TqSpepHw7"
    "/docs"     = "https://nerves.hexdocs.pm/getting-started.html"
    "/github"   = "https://github.com/nerves-project/nerves"
    "/livebook" = "https://github.com/nerves-livebook/nerves_livebook/"
    "/nbh"      = "https://pushin.eu/fhunleth/nerves-by-hand"
    "/news"     = "https://nerves-project.org/newsletter/"
    "/nsk"      = "https://protolux.io/store/nerves-starter-kit"
    "/oc"       = "https://opencollective.com/nerves-project"
  }
}
