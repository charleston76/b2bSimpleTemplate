#!/bin/bash
# Internal orchestration script called automatically by script #2

targetOrg=$1
storename=$2
networkId=$3
storeId=$4

function echo_attention() {
    echo -e "\033[0;32m$1\033[0m"
}

function error_and_exit() {
    echo -e "\033[0;31m$1\033[0m"
    exit 1
}

echo_attention "Step 3: Initializing relational entity linking for Store: $storename"

# Invoke product catalog population and pricing schema matrix execution
echo_attention "Step 4: Executing catalog ingestion and PPI sample data seed..."

# Execute script 5 and safely redirect standard logs, capturing only the final echo line
buyerGroupName=$(./scripts/bash/5-importProductSample.sh "$storename" "$storeId" | tail -n 1)

# Quick validation check on the string return
if [ -z "$buyerGroupName" ] || [[ "$buyerGroupName" == *"Error"* ]]; then
    error_and_exit "Execution Halting: Script 5 failed to return a valid Buyer Group identifier."
fi

echo_attention "Target operational Buyer Group identified: $buyerGroupName"

# Safely extract the generated Buyer Group database record ID
echo "SELECT Id FROM BuyerGroup WHERE Name='$buyerGroupName' LIMIT 1" > query.txt
buyerGroupId=$(sf data query --file query.txt -r csv | tail -n +2)

if [ -z "$buyerGroupId" ] || [[ "$buyerGroupId" == *"No rows returned"* ]]; then
    error_and_exit "Critical Linkage Error: Could not resolve valid database ID for Buyer Group: '$buyerGroupName'"
fi

# Establish junction mapping record between the created WebStore and the Buyer Group
echo_attention "Linking Buyer Group ID ($buyerGroupId) to the WebStore instance..."
sf data create record --sobject WebStoreBuyerGroup --values "WebStoreId='$storeId' BuyerGroupId='$buyerGroupId'"

rm -f query.txt
echo_attention "Database relationship matrix successfully deployed to target Sandbox."