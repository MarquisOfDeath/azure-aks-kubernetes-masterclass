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
