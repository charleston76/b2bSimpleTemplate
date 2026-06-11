#!/bin/sh
# Re-architected to avoid local temporary text transformations and safely mapping active sandbox guest profiles

storename=$1
buyergroupName=$2
storeId=$3
networkId=$4

function echo_attention() {
    echo -e "\033[0;32m$1\033[0m"
}

echo_attention "Step 6: Executing B2B unauthenticated guest browsing security mappings..."

# Ensure the WebStore to Digital Experience Network linking record exists
echo "Mapping WebStoreNetwork bridge for Experience Platform integration..."
sf data create record --sobject WebStoreNetwork --values "WebStoreId='$storeId' NetworkId='$networkId'" 2>/dev/null || echo "WebStoreNetwork linkage already active."

# Locate the system-generated Guest Buyer Profile associated with the Experience Site network metadata
echo "SELECT Id FROM BuyerGroup WHERE Name = '$buyergroupName' LIMIT 1" > query.txt
buyerGroupId=$(sf data query --file query.txt -r csv | tail -n +2)

# Fetch the Site Guest User Account/Profile reference through standard SOQL to map to the Buyer Group
echo "SELECT GuestBuyerProfileId FROM WebStore WHERE Id = '$storeId' LIMIT 1" > query.txt
guestBuyerProfileId=$(sf data query --file query.txt -r csv | tail -n +2)

if [ -n "$guestBuyerProfileId" ] && [[ "$guestBuyerProfileId" != *"No rows returned"* ]]; then
    echo "Registering Guest Profile as a valid Member of the PPI Buyer Group..."
    sf data create record --sobject BuyerGroupMember --values "BuyerId='$guestBuyerProfileId' BuyerGroupId='$buyerGroupId'" 2>/dev/null || echo "Guest Member already associated."
fi

# Publish the Digital Experience site to commit network community modifications
echo "Committing layout mutations to Digital Experience Cloud..."
sf community publish --name "PPI Customer Portal"

rm -f query.txt
echo_attention "Guest browsing infrastructure validation completed."