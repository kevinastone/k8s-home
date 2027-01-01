resource "sonarr_root_folder" "tv" {
  path = var.tv_root_folder_path
}

resource "sonarr_tag" "mobile" {
  label = "mobile"
}

resource "sonarr_download_client_config" "config" {
  enable_completed_download_handling = true
  auto_redownload_failed             = true
}

resource "sonarr_download_client_sabnzbd" "sabnzbd" {
  enable                     = true
  priority                   = 1
  name                       = "SABnzbd"
  host                       = var.sabnzbd_host
  port                       = var.sabnzbd_port
  api_key                    = var.sabnzbd_api_key
  tv_category                = var.sabnzbd_tv_category
  remove_completed_downloads = true
}

# resource "sonarr_download_client_qbittorrent" "qbittorrent" {
#   enable                     = false
#   priority                   = 1
#   name                       = "qBittorrent"
#   host                       = var.qbittorrent_host
#   port                       = var.qbittorrent_port
#   remove_completed_downloads = true
# }

resource "sonarr_root_folder" "tv_mobile" {
  provider = sonarr.mobile
  path     = var.mobile_root_folder_path
}

resource "sonarr_download_client_config" "mobile" {
  provider                           = sonarr.mobile
  enable_completed_download_handling = true
  auto_redownload_failed             = true
}

resource "sonarr_download_client_sabnzbd" "mobile_sabnzbd" {
  provider                   = sonarr.mobile
  enable                     = true
  priority                   = 1
  name                       = "SABnzbd"
  host                       = var.sabnzbd_host
  port                       = var.sabnzbd_port
  api_key                    = var.sabnzbd_api_key
  tv_category                = var.sabnzbd_tv_mobile_category
  remove_completed_downloads = true
}

data "sonarr_quality_profile" "mobile" {
  provider = sonarr.mobile
  name     = var.mobile_quality_profile_name
}

resource "sonarr_import_list_sonarr" "mobile" {
  provider             = sonarr.mobile
  name                 = "Sonarr (mobile)"
  enable_automatic_add = true
  should_monitor       = "all"
  series_type          = "standard"
  season_folder        = true
  root_folder_path     = sonarr_root_folder.tv_mobile.path
  quality_profile_id   = data.sonarr_quality_profile.mobile.id
  base_url             = var.sonarr_url
  api_key              = var.api_key
  tag_ids              = [sonarr_tag.mobile.id]
}
