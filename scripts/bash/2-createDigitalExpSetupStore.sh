#!/bin/bash
# Usage: ./scripts/bash/2-createDigitalExpSetupStore.sh <TargetOrgAliasOrUsername> <StoreName>
# Example: ./scripts/bash/2-createDigitalExpSetupStore.sh ppi-sandbox PPI_B2B_Store

function createNewQuery() {
    echo "$1" > query.txt
}

function removeTempFiles(){
    rm -f query.txt Data.json
}

function echo_attention() {
    echo -e "\033[0;32m$1\033[0m"
}

function error_and_exit() {
    echo -e "\033[0;31m$1\033[0m"
    exit 1
}

targetOrg=$1
storename=$2

# Validate mandatory environment input parameters
[ -z "$targetOrg" ] && error_and_exit "Error: Target sandbox alias or username must be specified."
[ -z "$storename" ] && error_and_exit "Error: WebStore target name must be specified."

# Enforce target org context global configuration for downstream execution
sf config set target-org "$targetOrg"

echo_attention "Step 1: Locating Network ID for existing 'PPI Customer Portal'..."
createNewQuery "SELECT Id FROM Network WHERE Name='PPI Customer Portal' LIMIT 1"
networkId=$(sf data query --file query.txt -r csv | tail -n +2)

if [ -z "$networkId" ] || [[ "$networkId" == *"No rows returned"* ]]; then
    error_and_exit "Critical Error: Digital Experience Site 'PPI Customer Portal' does not exist in this Sandbox."
fi
echo_attention "Network ID resolved: $networkId"

echo_attention "Step 2: Validating or creating WebStore record natively (No Commerce Plugin)..."
createNewQuery "SELECT Id FROM WebStore WHERE Name='$storename' LIMIT 1"
storeId=$(sf data query --file query.txt -r csv | tail -n +2)

if [ -z "$storeId" ] || [[ "$storeId" == *"No rows returned"* ]]; then
    # Insert WebStore record via standard SObject Data API bypassing the commerce setup plugin
    storeId=$(sf data create record --sobject WebStore --values "Name='$storename' Type='B2B' DefaultLanguage='en_US' SupportedLanguages='en_US'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
    echo_attention "WebStore record generated successfully with ID: $storeId"
else
    echo_attention "WebStore already present in the target sandbox. ID: $storeId"
fi

removeTempFiles

# Route the active execution directly to the store structure linking manager
./scripts/bash/3-setupStore.sh "$targetOrg" "$storename" "$networkId" "$storeId"