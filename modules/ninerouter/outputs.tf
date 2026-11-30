output "hostname" {
  value       = "${var.sub_domain}.${var.main_domain}"
  description = "9router hostname used by the HTTPS router and DNS record."
}
