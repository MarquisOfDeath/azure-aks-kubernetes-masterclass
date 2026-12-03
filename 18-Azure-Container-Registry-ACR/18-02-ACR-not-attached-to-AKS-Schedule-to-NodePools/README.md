---
title: Azure AKS Pull ACR using Service Principal
description: Pull Docker Images from Azure Container Registry using Service Principal to Azure AKS Node pools
---

# Azure AKS Pull Docker Images from ACR using Service Principal

## Step-00: Pre-requisites
- We should have Azure AKS Cluster Up and Running.
- We have created a new aksdemo2 cluster as part of Azure Virtual Nodes demo in previous section.
- We are going to leverage the same cluster for all 3 demos planned for Azure Container Registry and AKS.
```
# Configure Command Line Credentials
az aks get-credentials --name aksdemo2 --resource-group aks-rg2

# Verify Nodes
kubectl get nodes 
kubectl get nodes -o wide

# Verify aci-connector-linux
kubectl get pods -n kube-system

# Verify logs of ACI Connector Linux
kubectl logs -f $(kubectl get po -n kube-system | egrep -o 'aci-connector-linux-[A-Za-z0-9-]+') -n kube-system
```

## Step-01: Introduction
- We are going to pull Images from Azure Container Registry which is not attached to AKS Cluster. 
- We are going to do that using Azure Service Principals.
- Build a Docker Image from our Local Docker on our Desktop
- Push to Azure Container Registry
- Create Service Principal and using that create Kubernetes Secret. 
- Using Kubernetes Secret associated to Pod Specificaiton, pull the docker image from Azure Container Registry and Schedule on Azure AKS NodePools


[![Image](https://stacksimplify.com/course-images/azure-kubernetes-service-and-acr-nodepools.png "Azure AKS Kubernetes - Masterclass")](https://stacksimplify.com/course-images/azure-kubernetes-service-and-acr-nodepools.png)


## Step-02: Create Azure Container Registry
- Go to Services -> Container Registries
- Click on **Add**
- Subscription: StackSimplify-Paid-Subsciption
- Resource Group: acr-rg2
- Registry Name: acrdemo2ss   (NAME should be unique across Azure Cloud)
- Location: Central US
- SKU: Basic  (Pricing Note: $0.167 per day)
- Click on **Review + Create**
- Click on **Create**

## Step-02: Build Docker Image Locally
```
# Change Directory
cd docker-manifests
 
# Docker Build
docker build -t acr-app2:v1 .

# List Docker Images
docker images
docker images acr-app2:v1
```

## Step-03: Run locally and test
```
# Run locally and Test
docker run --name acr-app2 --rm -p 80:80 -d acr-app2:v1

# Access Application locally
http://localhost

# Stop Docker Image
docker stop acr-app2
```

## Step-04: Enable Docker Login for ACR Repository 
- Go to Services -> Container Registries -> acrdemo2ss
- Go to **Access Keys**
- Click on **Enable Admin User**
- Make a note of Username and password

## Step-05: Push Docker Image to Azure Container Registry

### Build, Test Locally, Tag and Push to ACR
```
# Export Command
export ACR_REGISTRY=acrdemo2ss.azurecr.io
export ACR_NAMESPACE=app2
export ACR_IMAGE_NAME=acr-app2
export ACR_IMAGE_TAG=v1
echo $ACR_REGISTRY, $ACR_NAMESPACE, $ACR_IMAGE_NAME, $ACR_IMAGE_TAG

# Login to ACR
docker login $ACR_REGISTRY

# Tag
docker tag acr-app2:v1  $ACR_REGISTRY/$ACR_NAMESPACE/$ACR_IMAGE_NAME:$ACR_IMAGE_TAG
It replaces as below
docker tag acr-app2:v1 acrdemo2ss.azurecr.io/app2/acr-app2:v1

# List Docker Images to verify
docker images acr-app2:v1
docker images $ACR_REGISTRY/$ACR_NAMESPACE/$ACR_IMAGE_NAME:$ACR_IMAGE_TAG

# Push Docker Images
docker push $ACR_REGISTRY/$ACR_NAMESPACE/$ACR_IMAGE_NAME:$ACR_IMAGE_TAG
```
### Verify Docker Image in ACR Repository
- Go to Services -> Container Registries -> acrdemo2ss
- Go to **Repositories** -> **app2/acr-app2**

## Step-05: Create Service Principal to access Azure Container Registry
- Review file: shell-script/generate-service-principal.sh
- Update ACR_NAME with your container registry name
- Update SERVICE_PRINCIPAL_NAME as desired

### Latest Script (Created by Shakti Swarup Mohanty)
```sh
#!/usr/bin/env bash

# ==============================================================================
#  SCRIPT:  create-acr-sp.sh
#  PURPOSE: Creates an Azure Service Principal named "acr-sp-demo" and grants
#           it read-only ("AcrPull") permission to your Azure Container Registry.
# ==============================================================================


# ------------------------------------------------------------------------------
#  SAFETY SETTINGS
# ------------------------------------------------------------------------------
#  -e : Stop the script immediately if any command fails.
#  -u : Stop the script if we accidentally use an undefined variable.
#  -o pipefail : Catch errors even when commands are chained with pipes (|).

set -euo pipefail


# ==============================================================================
#  STEP 1: DEFINE YOUR VARIABLES
# ==============================================================================
#  Change these values if you ever want to reuse this script for another ACR.

ACR_NAME="marquisofdeathacr"
SP_NAME="acr-sp-demo"


echo ""
echo "=================================================================="
echo "  Starting Service Principal Setup"
echo "  Target Registry   : $ACR_NAME"
echo "  Service Principal : $SP_NAME"
echo "=================================================================="
echo ""


# ==============================================================================
#  STEP 2: VERIFY YOU ARE LOGGED INTO AZURE
# ==============================================================================
#  Before creating anything, we check if your terminal session is logged into
#  Azure CLI. If not, the script stops and reminds you to run 'az login'.

echo "[1/4] Checking your Azure CLI login status..."

if ! az account show > /dev/null 2>&1; then
    echo ""
    echo "ERROR: You are not logged into Azure."
    echo "Please run 'az login' in your terminal first, then re-run this script."
    echo ""
    exit 1
fi

SUBSCRIPTION_NAME=$(az account show --query "name" --output tsv)
echo "      Success! Logged into subscription: $SUBSCRIPTION_NAME"
echo ""


# ==============================================================================
#  STEP 3: GET THE UNIQUE RESOURCE ID OF YOUR ACR
# ==============================================================================
#  Every resource in Azure has a unique path (Resource ID).
#  We fetch this ID so we can lock the Service Principal's permissions ONLY
#  to 'marquisofdeathacr'—and nowhere else in your Azure account.

echo "[2/4] Finding the Resource ID for '$ACR_NAME'..."

ACR_REGISTRY_ID=$(az acr show \
    --name "$ACR_NAME" \
    --query "id" \
    --output tsv)

# Double-check that the Resource ID is not empty
if [ -z "$ACR_REGISTRY_ID" ]; then
    echo ""
    echo "ERROR: Could not find ACR named '$ACR_NAME'."
    echo "Please check the registry name and make sure you are in the right subscription."
    echo ""
    exit 1
fi

echo "      Found ACR Resource ID:"
echo "      $ACR_REGISTRY_ID"
echo ""


# ==============================================================================
#  STEP 4: CREATE THE SERVICE PRINCIPAL & ASSIGN THE 'AcrPull' ROLE
# ==============================================================================
#  What happens here:
#    1. Azure creates a new Service Principal named "acr-sp-demo".
#    2. Azure assigns it the "AcrPull" role (allows pulling images, NOT pushing/deleting).
#    3. The scope is restricted strictly to $ACR_REGISTRY_ID.
#    4. We save the generated password into $SP_PASSWD because Azure hides it forever
#       once this command finishes.

echo "[3/4] Creating Service Principal '$SP_NAME' with 'AcrPull' access..."

SP_PASSWD=$(az ad sp create-for-rbac \
    --name "$SP_NAME" \
    --scopes "$ACR_REGISTRY_ID" \
    --role AcrPull \
    --query "password" \
    --output tsv)

echo "      Service Principal created and role assigned!"
echo ""


# ==============================================================================
#  STEP 5: FETCH THE CLIENT ID (USERNAME) OF THE NEW SERVICE PRINCIPAL
# ==============================================================================
#  The previous command gave us the password. Now we look up the Service Principal
#  by name to grab its Application ID (also called Client ID), which acts as the
#  username when logging into ACR.

echo "[4/4] Retrieving the Client ID (Username) for '$SP_NAME'..."

SP_APP_ID=$(az ad sp list \
    --display-name "$SP_NAME" \
    --query "[0].appId" \
    --output tsv)

echo "      Client ID retrieved!"
echo ""


# ==============================================================================
#  STEP 6: DISPLAY CREDENTIALS & NEXT STEPS
# ==============================================================================

echo "=================================================================="
echo "  SETUP COMPLETE! SAVE THESE CREDENTIALS SECURELY"
echo "=================================================================="
echo ""
echo "  ACR Server URL        : $ACR_NAME.azurecr.io"
echo "  Service Principal Name: $SP_NAME"
echo "  Client ID (Username)  : $SP_APP_ID"
echo "  Client Secret (Pass)  : $SP_PASSWD"
echo ""
echo "=================================================================="
echo "  NEXT STEP: CREATE YOUR KUBERNETES SECRET"
echo "=================================================================="
echo ""
echo "Copy and run the command below to save these credentials in AKS:"
echo ""
echo "kubectl create secret docker-registry acr-sp-secret \\"
echo "  --namespace default \\"
echo "  --docker-server=$ACR_NAME.azurecr.io \\"
echo "  --docker-username=$SP_APP_ID \\"
echo "  --docker-password='$SP_PASSWD'"
echo ""

```


### NEW SCRIPT - UPDATED ON 22-MAY-2024 - Updated SP_PASSWD with SUBSCRIPTION_ID
```sh
#!/bin/bash
# This script requires Azure CLI version 2.25.0 or later. Check version with `az --version`.

# Modify for your environment.
# ACR_NAME: The name of your Azure Container Registry
# SERVICE_PRINCIPAL_NAME: Must be unique within your AD tenant
ACR_NAME=acrdemo2ss
SERVICE_PRINCIPAL_NAME=acr-sp-demo

# Obtain the full registry ID for subsequent command args
ACR_REGISTRY_ID=$(az acr show --name $ACR_NAME --query id --output tsv)

# Get subscription ID
SUBSCRIPTION_ID=$(az account show --query id -o tsv)


# Create the service principal with rights scoped to the registry.
# Default permissions are for docker pull access. Modify the '--role'
# argument value as desired:
# acrpull:     pull only
# acrpush:     push and pull
# owner:       push, pull, and assign roles
## IMPORTANT NOTE: REPLACE SUBSCRIPTION_ID with your subscription ID
SP_PASSWD=$(az ad sp create-for-rbac --name $SERVICE_PRINCIPAL_NAME --scopes $ACR_REGISTRY_ID --scope subscriptions/$SUBSCRIPTION_ID --role acrpull --query "password" --output tsv)

SP_APP_ID=$(az ad sp list --display-name $SERVICE_PRINCIPAL_NAME --query [].appId --output tsv)

# Output the service principal's credentials; use these in your services and
# applications to authenticate to the container registry.
echo "Service principal ID: $SP_APP_ID"
echo "Service principal password: $SP_PASSWD"
```

### OLD SCRIPT V2 (BEFORE MAY2024) - NOT VALID - JUST FOR REFERENCE
```sh
#!/bin/bash
# This script requires Azure CLI version 2.25.0 or later. Check version with `az --version`.

# Modify for your environment.
# ACR_NAME: The name of your Azure Container Registry
# SERVICE_PRINCIPAL_NAME: Must be unique within your AD tenant
ACR_NAME=acrdemo2ss
SERVICE_PRINCIPAL_NAME=acr-sp-demo

# Obtain the full registry ID for subsequent command args
ACR_REGISTRY_ID=$(az acr show --name $ACR_NAME --query id --output tsv)

# Create the service principal with rights scoped to the registry.
# Default permissions are for docker pull access. Modify the '--role'
# argument value as desired:
# acrpull:     pull only
# acrpush:     push and pull
# owner:       push, pull, and assign roles
## IMPORTANT NOTE: REPLACE SUBSCRIPTION_ID with your subscription ID
SP_PASSWD=$(az ad sp create-for-rbac --name $SERVICE_PRINCIPAL_NAME --scopes $ACR_REGISTRY_ID --role acrpull --query password --output tsv)

SP_APP_ID=$(az ad sp list --display-name $SERVICE_PRINCIPAL_NAME --query [].appId --output tsv)

# Output the service principal's credentials; use these in your services and
# applications to authenticate to the container registry.
echo "Service principal ID: $SP_APP_ID"
echo "Service principal password: $SP_PASSWD"
```

### OLD SCRIPT V1 - NOT VALID - JUST FOR REFERENCE
```sh
#!/bin/bash

# Modify for your environment.
# ACR_NAME: The name of your Azure Container Registry
# SERVICE_PRINCIPAL_NAME: Must be unique within your AD tenant
#ACR_NAME=<container-registry-name>
ACR_NAME=acrdemo2ss
SERVICE_PRINCIPAL_NAME=acr-sp-demo

# Obtain the full registry ID for subsequent command args
ACR_REGISTRY_ID=$(az acr show --name $ACR_NAME --query id --output tsv)

# Create the service principal with rights scoped to the registry.
# Default permissions are for docker pull access. Modify the '--role'
# argument value as desired:
# acrpull:     pull only
# acrpush:     push and pull
# owner:       push, pull, and assign roles
SP_PASSWD=$(az ad sp create-for-rbac --name http://$SERVICE_PRINCIPAL_NAME --scopes $ACR_REGISTRY_ID --role acrpull --query password --output tsv)
SP_APP_ID=$(az ad sp show --id http://$SERVICE_PRINCIPAL_NAME --query appId --output tsv)

# Output the service principal's credentials; use these in your services and
# applications to authenticate to the container registry.
echo "Service principal ID: $SP_APP_ID"
echo "Service principal password: $SP_PASSWD"
```
### Using Windows
```sh
$ACR_NAME='aks2021'
$SERVICE_PRINCIPAL_NAME='acr-sp-demo'
$ACR_REGISTRY_ID=$(az acr show --name $ACR_NAME --query id --output tsv)
 
$SP_PASSWD=$(az ad sp create-for-rbac --name http://$SERVICE_PRINCIPAL_NAME --scopes $ACR_REGISTRY_ID --role acrpull --query password --output tsv)
$SP_APP_ID=$(az ad app list --display-name http://$SERVICE_PRINCIPAL_NAME --query [].appId --output tsv)
```

## Step-06: Create Image Pull Secret
```
# Template
kubectl create secret docker-registry <secret-name> \
    --namespace <namespace> \
    --docker-server=<container-registry-name>.azurecr.io \
    --docker-username=<service-principal-ID> \
    --docker-password=<service-principal-password>

# Replace
kubectl create secret docker-registry acrdemo2ss-secret \
    --namespace default \
    --docker-server=acrdemo2ss.azurecr.io \
    --docker-username=80beacfe-7176-4ff5-ad22-dbb15528a9a8 \
    --docker-password=0zjUzGzSx3_.xi1SC40VcWkdVyl8Ml8QNj    

# List Secrets
kubectl get secrets    
```


## Step-07: Review, Update & Deploy to AKS & Test
### Update Deployment Manifest with Image Name, ImagePullSecrets
```yaml
    spec:
      containers:
        - name: acrdemo-localdocker
          image: acrdemo2ss.azurecr.io/app2/acr-app2:v1
          imagePullPolicy: Always
          ports:
            - containerPort: 80
      imagePullSecrets:
        - name: acrdemo2ss-secret           
```

### Deploy to AKS and Test
```
# Deploy
kubectl apply -f kube-manifests/

# List Pods
kubectl get pods

# Describe Pod
kubectl describe pod <pod-name>

# Get Load Balancer IP
kubectl get svc

# Access Application
http://<External-IP-from-get-service-output>
```

## Step-07: Clean-Up
```
# Delete Applications
kubectl delete -f kube-manifests/
```


## References
- [Azure Container Registry Authentication - Options](https://docs.microsoft.com/en-us/azure/container-registry/container-registry-authentication)
- [Pull images from an Azure container registry to a Kubernetes cluster](https://docs.microsoft.com/en-us/azure/container-registry/container-registry-auth-kubernetes)
