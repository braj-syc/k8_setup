#!/bin/bash
# Fail-safe Kubernetes Master Setup Script
# Ubuntu 24.04 LTS
# Author: Azureuser

set -euo pipefail

# Function to check last command
check_success() {
  if [ $? -ne 0 ]; then
    echo "ERROR: $1 failed. Exiting."
    exit 1
  fi
}

# Function to wait for pods to be ready
wait_for_pods() {
  namespace=$1
  echo "Waiting for all pods in namespace '$namespace' to be Running..."
  while true; do
    not_ready=$(kubectl get pods -n $namespace --no-headers 2>/dev/null | grep -v 'Running\|Completed' || true)
    if [ -z "$not_ready" ]; then
      echo "All pods in '$namespace' are Running."
      break
    else
      echo "Pods not ready yet, waiting 5s..."
      sleep 5
    fi
  done
}

echo "===== Updating system packages ====="
sudo apt update && sudo apt upgrade -y
check_success "System update"

echo "===== Disabling swap ====="
sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab
check_success "Swap disable"

echo "===== Loading kernel modules ====="
cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
sudo modprobe overlay
sudo modprobe br_netfilter
check_success "Kernel modules load"

echo "===== Setting sysctl params ====="
cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sudo sysctl --system
check_success "Sysctl params"

echo "===== Installing containerd ====="
sudo apt install -y containerd
check_success "Containerd install"

echo "===== Configuring containerd ====="
sudo mkdir -p /etc/containerd
sudo containerd config default | sudo tee /etc/containerd/config.toml
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl restart containerd
sudo systemctl enable containerd
check_success "Containerd config and restart"

echo "===== Installing Kubernetes components ====="
sudo apt install -y apt-transport-https ca-certificates curl gnupg
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.29/deb/Release.key | sudo gpg --dearmor -o /usr/share/keyrings/kubernetes-archive-keyring.gpg
echo 'deb [signed-by=/usr/share/keyrings/kubernetes-archive-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.29/deb/ /' | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo apt update
sudo apt install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl
check_success "Kubernetes install"

echo "===== Initializing Kubernetes master ====="
sudo kubeadm init --pod-network-cidr=192.168.0.0/16
check_success "kubeadm init"

echo "===== Setting up kubeconfig ====="
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config
check_success "Kubeconfig setup"

echo "===== Installing Calico network plugin ====="
kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.27.2/manifests/calico.yaml
check_success "Calico install"

wait_for_pods kube-system

echo "===== Master node setup complete ====="
echo "===== Worker join command ====="
sudo kubeadm token create --print-join-command
