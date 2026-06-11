#!/bin/bash
# Internal orchestration script called automatically by script #2

targetOrg=$1
storename=$2
networkId=$3
storeId=$4

function echo_attention() {
    echo -e "\033[0;32m$1\033[0m"
}

echo_attention "Step 3: Initializing relational entity linking for Store: $storename"

# Invoke product catalog population and pricing schema matrix execution
echo_attention "Step 4: Executing catalog ingestion and PPI sample data seed..."
buyerGroupName=$(./scripts/bash/5-importProductSample.sh "$storename" "$storeId")

echo_attention "Target operational Buyer Group identified: $buyerGroupName"

# Safely extract the generated Buyer Group database record ID
echo "SELECT Id FROM BuyerGroup WHERE Name='$buyerGroupName' LIMIT 1" > query.txt
buyerGroupId=$(sf data query --file query.txt -r csv | tail -n +2)

# Establish junction mapping record between the created WebStore and the Buyer Group
echo_attention "Linking Buyer Group to the WebStore instance..."
sf data create record --sobject WebStoreBuyerGroup --values "WebStoreId='$storeId' BuyerGroupId='$buyerGroupId'"

# # Execute guest browsing settings and digital network infrastructure bindings
# ./scripts/bash/4-b2bGuestBrowsing.sh "$storename" "$buyerGroupName" "$storeId" "$networkId"

# # Execute programmatic media allocation to link industrial products to imagery
# ./scripts/bash/6-importProductMedia.sh "$storename" "$storeId" "$networkId"

rm -f query.txt
echo_attention "Database relationship matrix successfully deployed to target Sandbox."