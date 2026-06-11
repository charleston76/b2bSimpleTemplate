#!/bin/bash
# ./scripts/bash/ppi-fix-store.sh <orgAlias>
# Example: ./scripts/bash/ppi-fix-store.sh devCharl
#
# Reconciles the PPI_B2B_Store: checks what exists, creates only what is missing,
# using the CORRECT Salesforce commerce objects. Safe to re-run (idempotent).
#
# Fixes the gaps left by the previous attempt:
#  - WebStoreNetwork link (store <-> "PPI Customer Portal")  [was missing]
#  - ProductCatalog (NOT "Catalog") + ProductCategory + ProductCategoryProduct
#  - WebStoreCatalog with correct fields (SalesStoreId + ProductCatalogId)
#  - CommerceEntitlementPolicy + CommerceEntitlementProduct + CommerceEntitlementBuyerGroup [was missing entirely -> products invisible]
#  - WebStorePricebook + BuyerGroupPricebook + WebStoreBuyerGroup
#
# Does NOT enable guest browsing (matches production).
# After running: rebuild the search index manually (Commerce app > Store > Settings > Commerce Einstein > Reindex).

STORE_NAME="PPI_B2B_Store"
NETWORK_NAME="PPI Customer Portal"

function q() {
    # Run a SOQL query, return first data row (no header). Usage: q "SELECT ..."
    echo "$1" > query.txt
    sf data query --file query.txt -r csv 2>/dev/null | tail -n +2 | head -n 1
}

function ok()   { echo -e "\033[0;32m$1\033[0m"; }
function warn() { echo -e "\033[0;33m$1\033[0m"; }
function err()  { echo -e "\033[0;31m$1\033[0m"; }

function createId() {
    # Create a record and echo its Id. Usage: createId <SObject> "<field=val ...>"
    sf data create record --sobject "$1" --values "$2" --json 2>/dev/null \
        | grep -o '"id": *"[^"]*"' | head -n 1 | grep -o '[a-zA-Z0-9]\{15,18\}'
}

if [ -z "$1" ]; then
    err "Usage: ppi-fix-store.sh <orgAlias>"
    exit 1
fi
orgAlias=$1
sf config set target-org "$orgAlias" >/dev/null

ok "=== PPI Store reconciliation starting ==="

#############################################
# 0. Resolve Store + Network (must exist)
#############################################
storeId=$(q "SELECT Id FROM WebStore WHERE Name='$STORE_NAME' LIMIT 1")
networkId=$(q "SELECT Id FROM Network WHERE Name='$NETWORK_NAME' LIMIT 1")

[ -z "$storeId" ]   && err "WebStore '$STORE_NAME' not found. Aborting."   && exit 1
[ -z "$networkId" ] && err "Network '$NETWORK_NAME' not found. Aborting." && exit 1
ok "WebStore: $storeId | Network: $networkId"

#############################################
# 1. WebStoreNetwork link (the missing bridge)
#############################################
wsnId=$(q "SELECT Id FROM WebStoreNetwork WHERE WebStoreId='$storeId' AND NetworkId='$networkId' LIMIT 1")
if [ -z "$wsnId" ]; then
    warn "WebStoreNetwork missing -> creating link"
    wsnId=$(createId "WebStoreNetwork" "WebStoreId='$storeId' NetworkId='$networkId'")
    ok "WebStoreNetwork created: $wsnId"
else
    ok "WebStoreNetwork already linked: $wsnId"
fi

#############################################
# 2. Standard Pricebook (activate)
#############################################
stdPbId=$(q "SELECT Id FROM Pricebook2 WHERE IsStandard=true LIMIT 1")
sf data update record --sobject Pricebook2 --record-id "$stdPbId" --values "IsActive=true" >/dev/null 2>&1
ok "Standard Pricebook active: $stdPbId"

#############################################
# 3. ProductCatalog (correct object)
#############################################
catalogName="PPI Product Catalog"
catalogId=$(q "SELECT Id FROM ProductCatalog WHERE Name='$catalogName' LIMIT 1")
if [ -z "$catalogId" ]; then
    catalogId=$(createId "ProductCatalog" "Name='$catalogName'")
    ok "ProductCatalog created: $catalogId"
else
    ok "ProductCatalog exists: $catalogId"
fi

#############################################
# 4. Categories
#############################################
declare -A catIds
for c in "Idlers" "Pulleys" "Take-Ups"; do
    cid=$(q "SELECT Id FROM ProductCategory WHERE Name='$c' AND CatalogId='$catalogId' LIMIT 1")
    if [ -z "$cid" ]; then
        cid=$(createId "ProductCategory" "Name='$c' CatalogId='$catalogId'")
        ok "Category '$c' created: $cid"
    else
        ok "Category '$c' exists: $cid"
    fi
    catIds[$c]=$cid
done

#############################################
# 5. Store <-> Catalog (correct fields)
#############################################
wscId=$(q "SELECT Id FROM WebStoreCatalog WHERE SalesStoreId='$storeId' AND ProductCatalogId='$catalogId' LIMIT 1")
if [ -z "$wscId" ]; then
    wscId=$(createId "WebStoreCatalog" "SalesStoreId='$storeId' ProductCatalogId='$catalogId'")
    ok "WebStoreCatalog created: $wscId"
else
    ok "WebStoreCatalog exists: $wscId"
fi

#############################################
# 6. Store Pricebook + Buyer Group + Entitlement Policy
#############################################
storePbName="$STORE_NAME Pricebook"
storePbId=$(q "SELECT Id FROM Pricebook2 WHERE Name='$storePbName' LIMIT 1")
if [ -z "$storePbId" ]; then
    storePbId=$(createId "Pricebook2" "Name='$storePbName' IsActive=true Description='PPI store pricebook'")
    ok "Store Pricebook created: $storePbId"
else
    ok "Store Pricebook exists: $storePbId"
fi

bgName="$STORE_NAME Buyer Group"
bgId=$(q "SELECT Id FROM BuyerGroup WHERE Name='$bgName' LIMIT 1")
if [ -z "$bgId" ]; then
    bgId=$(createId "BuyerGroup" "Name='$bgName'")
    ok "BuyerGroup created: $bgId"
else
    ok "BuyerGroup exists: $bgId"
fi

epName="$STORE_NAME Entitlement Policy"
epId=$(q "SELECT Id FROM CommerceEntitlementPolicy WHERE Name='$epName' LIMIT 1")
if [ -z "$epId" ]; then
    epId=$(createId "CommerceEntitlementPolicy" "Name='$epName' IsActive=true CanViewProduct=true CanViewPrice=true")
    ok "EntitlementPolicy created: $epId"
else
    ok "EntitlementPolicy exists: $epId"
fi

#############################################
# 7. Products + full wiring per SKU
#############################################
# SKU|Name|Description|Category|Price
products=(
"C5-35TE-36SB|Equal Troughing Idler C5 35deg 36in|CEMA C5 equal troughing idler, 35 degree, 36in belt.|Idlers|189.00"
"C5-20TE-36SB|Equal Troughing Idler C5 20deg 36in|CEMA C5 equal troughing idler, 20 degree, 36in belt.|Idlers|189.00"
"B5-35TE-24SB|Equal Troughing Idler B5 35deg 24in|CEMA B5 equal troughing idler, 35 degree, 24in belt.|Idlers|159.00"
"C6-IMP-36SB|Impact Troughing Idler C6 36in|CEMA C6 impact idler for loading zones, 36in belt.|Idlers|245.00"
"DP-1224-XT|Pro Duty Drum Pulley 12x24 XT|Drum pulley 12in dia x 24in face, XT bushing.|Pulleys|1450.00"
"WP-1224-XT|Wing Pulley 12x24 XT|Self-cleaning wing pulley 12in dia x 24in face, XT bushing.|Pulleys|1190.00"
"HWP-1424-XT|Herringbone Wing Pulley 14x24 XT|Herringbone wing pulley 14in dia x 24in face, XT bushing.|Pulleys|1390.00"
"TUF-518|Take-Up Frame 5in x 18in|Take-up frame, 5in bearing dia, 18in travel.|Take-Ups|620.00"
)

for line in "${products[@]}"; do
    IFS='|' read -r sku name desc cat price <<< "$line"

    pId=$(q "SELECT Id FROM Product2 WHERE StockKeepingUnit='$sku' LIMIT 1")
    if [ -z "$pId" ]; then
        pId=$(createId "Product2" "Name='$name' StockKeepingUnit='$sku' ProductCode='$sku' IsActive=true Description='$desc'")
        ok "Product $sku created: $pId"
    else
        ok "Product $sku exists: $pId"
    fi
    [ -z "$pId" ] && err "  could not resolve $sku, skipping wiring" && continue

    # Standard PricebookEntry
    pbe=$(q "SELECT Id FROM PricebookEntry WHERE Product2Id='$pId' AND Pricebook2Id='$stdPbId' LIMIT 1")
    [ -z "$pbe" ] && createId "PricebookEntry" "Product2Id='$pId' Pricebook2Id='$stdPbId' UnitPrice=$price IsActive=true" >/dev/null && echo "  + std price"

    # Store PricebookEntry
    spbe=$(q "SELECT Id FROM PricebookEntry WHERE Product2Id='$pId' AND Pricebook2Id='$storePbId' LIMIT 1")
    [ -z "$spbe" ] && createId "PricebookEntry" "Product2Id='$pId' Pricebook2Id='$storePbId' UnitPrice=$price IsActive=true UseStandardPrice=false" >/dev/null && echo "  + store price"

    # Category link
    cid=${catIds[$cat]}
    pcp=$(q "SELECT Id FROM ProductCategoryProduct WHERE ProductId='$pId' AND ProductCategoryId='$cid' LIMIT 1")
    [ -z "$pcp" ] && createId "ProductCategoryProduct" "ProductId='$pId' ProductCategoryId='$cid'" >/dev/null && echo "  + category $cat"

    # Entitlement
    cep=$(q "SELECT Id FROM CommerceEntitlementProduct WHERE ProductId='$pId' AND PolicyId='$epId' LIMIT 1")
    [ -z "$cep" ] && createId "CommerceEntitlementProduct" "ProductId='$pId' PolicyId='$epId'" >/dev/null && echo "  + entitlement"
done

#############################################
# 8. Buyer Group <-> Pricebook / Entitlement ; Store <-> Pricebook / BuyerGroup
#############################################
bgpb=$(q "SELECT Id FROM BuyerGroupPricebook WHERE BuyerGroupId='$bgId' AND Pricebook2Id='$storePbId' LIMIT 1")
[ -z "$bgpb" ] && createId "BuyerGroupPricebook" "BuyerGroupId='$bgId' Pricebook2Id='$storePbId' IsActive=true" >/dev/null && ok "BuyerGroupPricebook linked"

cebg=$(q "SELECT Id FROM CommerceEntitlementBuyerGroup WHERE BuyerGroupId='$bgId' AND PolicyId='$epId' LIMIT 1")
[ -z "$cebg" ] && createId "CommerceEntitlementBuyerGroup" "BuyerGroupId='$bgId' PolicyId='$epId'" >/dev/null && ok "EntitlementBuyerGroup linked"

wspb=$(q "SELECT Id FROM WebStorePricebook WHERE WebStoreId='$storeId' AND Pricebook2Id='$storePbId' LIMIT 1")
[ -z "$wspb" ] && createId "WebStorePricebook" "WebStoreId='$storeId' Pricebook2Id='$storePbId' IsActive=true" >/dev/null && ok "WebStorePricebook linked"

wsbg=$(q "SELECT Id FROM WebStoreBuyerGroup WHERE WebStoreId='$storeId' AND BuyerGroupId='$bgId' LIMIT 1")
[ -z "$wsbg" ] && createId "WebStoreBuyerGroup" "WebStoreId='$storeId' BuyerGroupId='$bgId'" >/dev/null && ok "WebStoreBuyerGroup linked"

rm -f query.txt

ok ""
ok "=== Reconciliation complete ==="
warn "MANUAL steps still required:"
warn " 1. Rebuild search index: Commerce app > select PPI_B2B_Store > Settings > Commerce Einstein > Reindex"
warn " 2. Publish the site if needed: sf community publish --name \"$NETWORK_NAME\""
warn " 3. Map an Account to the Buyer Group to test as a buyer (BuyerGroupMember + BuyerAccount)."
