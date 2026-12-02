variable "region" {
  type    = string
  default = "us-east-1"
}

variable "dr_region" {
  type    = string
  default = "us-west-2"
}

variable "retention_days" {
  description = "How long recovery points are kept"
  type        = number
  default     = 7
}
