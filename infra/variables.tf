variable "region"                  { 
  type = string  
  default = "eu-north-1" 
}

variable "project_name" {
  type = string
  default = "demo-mtls"
}

# Networking variables
variable "vpc_cidr" {
  type = string
}
variable "public_cidr" {
  type = string
}
variable "private_cidr" {
  type = string
}
variable "az" {
  type = string
}


# Security Groups
variable "my_ip_cidr" {
  type = string
}

# S3
variable "bucket_name"             { type = string }
variable "force_destroy" { 
  type = bool    
  default = true 
}
variable "enable_kms" { 
  type = bool    
  default = true 
}

# KMS
variable "alias" { 
  type = string  
  default = "mtls" 
}
variable "enable_key_rotation" { 
  type = bool    
  default = true 
}
variable "deletion_window_in_days" { 
  type = number  
  default = 7 
}

# Secrets (names)
variable "proxy_secret_name" { 
  type = string  
  default = "mtls/proxy/materials" 
}
variable "upstream_secret_name" { 
  type = string  
  default = "mtls/upstream/materials" 
}

# EC2
variable "proxy_instance_type" {
  description = "Instance type for the proxy EC2"
  type        = string
  default     = "t3.micro"
}

variable "upstream_instance_type" {
  description = "Instance type for the upstream EC2"
  type        = string
  default     = "t3.micro"
}

variable "ssh_key_name" {
  description = "SSH key pair name for EC2 instances (optional, leave empty to disable SSH)"
  type        = string
  default     = ""
}

variable "enable_detailed_monitoring" {
  description = "Enable detailed CloudWatch monitoring for EC2 instances"
  type        = bool
  default     = false
}

# Optional tagging (if you plan to add tags in more places)
variable "tags" {
  description = "Extra tags applied to resources"
  type        = map(string)
  default     = {}
}
