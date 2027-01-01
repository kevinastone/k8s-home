variable "sonarr_url" {
  type        = string
  description = "Sonarr API URL"
  default     = "http://sonarr:8989"
}

variable "api_key" {
  type        = string
  description = "Sonarr API key"
  sensitive   = true
}

variable "tv_root_folder_path" {
  type        = string
  description = "Sonarr TV root folder path"
  default     = "/storage/media/tv"
}

variable "sabnzbd_host" {
  type        = string
  description = "SABnzbd hostname or service name"
  default     = "sabnzbd"
}

variable "sabnzbd_port" {
  type        = number
  description = "SABnzbd port"
  default     = 8080
}

variable "sabnzbd_api_key" {
  type        = string
  description = "SABnzbd API key"
  sensitive   = true
}


variable "sabnzbd_tv_category" {
  type        = string
  description = "SABnzbd category for TV"
  default     = "tv"
}

variable "mobile_sonarr_url" {
  type        = string
  description = "Sonarr Mobile API URL"
  default     = "http://sonarr-mobile:8989"
}

variable "sonarr_mobile_api_key" {
  type        = string
  description = "Sonarr Mobile API key"
  sensitive   = true
}

variable "mobile_root_folder_path" {
  type        = string
  description = "Sonarr Mobile root folder path"
  default     = "/storage/media/tv-mobile"
}

variable "mobile_quality_profile_name" {
  type        = string
  description = "Quality profile name synced by Recyclarr for Sonarr Mobile"
  default     = "Mobile (x265)"
}

variable "sabnzbd_tv_mobile_category" {
  type        = string
  description = "SABnzbd category for TV Mobile"
  default     = "tv-mobile"
}

