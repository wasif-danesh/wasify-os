output "nodes" {
  description = "The k3s VMs: name, Proxmox node, IP and role."
  value = {
    for name, vm in local.vms : name => {
      proxmox_node = vm.node
      vm_id        = vm.vm_id
      ip           = vm.ip
      role         = vm.role
    }
  }
}

output "kubeconfig_command" {
  description = "Copy the cluster's kubeconfig to this Mac once wasify-cp-1 is up."
  value       = "ssh wasify@${local.first_server} sudo cat /etc/rancher/k3s/k3s.yaml | sed 's/127.0.0.1/${local.first_server}/' > ~/.kube/wasify-os.yaml"
}
