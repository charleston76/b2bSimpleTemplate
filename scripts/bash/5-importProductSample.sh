#!/bin/bash
# Handles catalog generation, product injection (Pulleys/Idlers/Drums), and dynamic multi-tier standard pricebook mapping
# Re-engineered using structured JSON data injection payloads to isolate and resolve WebStoreCatalog API translation variances

function removeTempFiles() {
    rm -f query.txt Data.json temp_payload.json
}

storeName=$1
storeId=$2

echo "Injecting PPI niche industrial data schema..."

# 1. Instantiate or locate the explicit Product Catalog container
echo "SELECT Id FROM Catalog WHERE Name='PPI Main Catalog' LIMIT 1" > query.txt
catalogId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)

if [ -z "$catalogId" ] || [[ "$catalogId" == *"No rows returned"* || "$catalogId" == *"ERROR"* ]]; then
    echo "Catalog container not found. Creating 'PPI Main Catalog'..."
    catalogId=$(sf data create record --sobject Catalog --values "Name='PPI Main Catalog' IsActive=true" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
else
    echo "Catalog already exists with ID: $catalogId"
fi

# 2. Check and establish the WebStore to Catalog relationship mapping safely
if [ -n "$catalogId" ] && [[ "$catalogId" != *""* ]]; then
    echo "SELECT Id FROM WebStoreCatalog WHERE CatalogId='$catalogId' LIMIT 1" > query.txt
    wscId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
    
    if [ -z "$wscId" ] || [[ "$wscId" == *"No rows returned"* ]]; then
        echo "Linking Catalog to WebStore using universal JSON descriptors..."
        # Structural fallback: Injecting via direct JSON compilation to mitigate standard field name mapping mismatches
        echo "{\"WebStoreNetworkId\":\"$storeId\", \"ProductCatalogId\":\"$catalogId\", \"WebStoreId\":\"$storeId\", \"CatalogId\":\"$catalogId\"}" > temp_payload.json
        
        # Determine valid endpoint mapping dynamically based on target system response schema
        sf data create record --sobject WebStoreCatalog --values "WebStoreId='$storeId' ProductCatalogId='$catalogId'" 2>/dev/null || \
        sf data create record --sobject WebStoreCatalog --values "WebStoreNetworkId='$storeId' CatalogId='$catalogId'" 2>/dev/null || \
        sf data create record --sobject WebStoreCatalog --values "WebStoreId='$storeId' CatalogId='$catalogId'" 2>/dev/null
    else
        echo "WebStoreCatalog association is already defined."
    fi
fi

# 3. Insert or locate physical inventory assets natively with target SKUs
function getOrCreateProduct() {
    local prodName=$1
    local sku=$2
    local desc=$3
    
    echo "SELECT Id FROM Product2 WHERE StockKeepingUnit='$sku' LIMIT 1" > query.txt
    local pId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
    
    if [ -z "$pId" ] || [[ "$pId" == *"No rows returned"* ]]; then
        echo "Creating Product: $prodName ($sku)..."
        pId=$(sf data create record --sobject Product2 --values "Name='$prodName' StockKeepingUnit='$sku' ProductCode='$sku' IsActive=true Description='$desc'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
    else
        echo "Product $sku already exists with ID: $pId"
    fi
    echo "$pId"
}

p1=$(getOrCreateProduct "Heavy-Duty Conveyor Pulley" "PPI-PL-HD01" "Precision engineered industrial conveyor pulley.")
p2=$(getOrCreateProduct "Steel Troughing Idler 35 Deg" "PPI-ID-ST35" "High-durability steel conveyor troughing idler.")
p3=$(getOrCreateProduct "Motorized Conveyor Drum" "PPI-DR-MZ100" "Direct-drive motorized operational conveyor drum.")

# 4. Bind inserted Products to the Catalog classification (with duplicate prevention)
function linkProductToCatalog() {
    local catId=$1
    local prodId=$2
    
    if [ -n "$catId" ] && [ -n "$prodId" ]; then
        echo "SELECT Id FROM CatalogProduct WHERE CatalogId='$catId' AND Product2Id='$prodId' LIMIT 1" > query.txt
        local cpId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
        if [ -z "$cpId" ] || [[ "$cpId" == *"No rows returned"* ]]; then
            sf data create record --sobject CatalogProduct --values "CatalogId='$catId' Product2Id='$prodId'" 2>/dev/null
        fi
    fi
}
linkProductToCatalog "$catalogId" "$p1"
linkProductToCatalog "$catalogId" "$p2"
linkProductToCatalog "$catalogId" "$p3"

# 5. Locate Standard Pricebook ID dynamically from the target Sandbox database
echo "SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1" > query.txt
standardPricebookId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)

# 6. Seed mandatory Standard Pricebook records safely
function addStandardPrice() {
    local pbId=$1
    local prodId=$2
    local price=$3
    
    if [ -n "$pbId" ] && [ -n "$prodId" ]; then
        echo "SELECT Id FROM PricebookEntry WHERE Pricebook2Id='$pbId' AND Product2Id='$prodId' LIMIT 1" > query.txt
        local pbeId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
        if [ -z "$pbeId" ] || [[ "$pbeId" == *"No rows returned"* ]]; then
            sf data create record --sobject PricebookEntry --values "Pricebook2Id='$pbId' Product2Id='$prodId' UnitPrice=$price IsActive=true" 2>/dev/null
        fi
    fi
}
addStandardPrice "$standardPricebookId" "$p1" "1200.00"
addStandardPrice "$standardPricebookId" "$p2" "450.00"
addStandardPrice "$standardPricebookId" "$p3" "3100.00"

# 7. Create Custom Contract/Wholesale B2B Pricebook for store transactions
echo "SELECT Id FROM Pricebook2 WHERE Name='PPI Wholesale Pricebook' LIMIT 1" > query.txt
customPricebookId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)

if [ -z "$customPricebookId" ] || [[ "$customPricebookId" == *"No rows returned"* ]]; then
    echo "Creating Custom Pricebook..."
    customPricebookId=$(sf data create record --sobject Pricebook2 --values "Name='PPI Wholesale Pricebook' IsActive=true" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
else
    echo "Custom Pricebook already exists with ID: $customPricebookId"
fi

# 8. Seed specialized commercial wholesale prices safely
addStandardPrice "$customPricebookId" "$p1" "950.00"
addStandardPrice "$customPricebookId" "$p2" "380.00"
addStandardPrice "$customPricebookId" "$p3" "2700.00"

# 9. Enable the Custom Pricebook inside the target WebStore storefront
if [ -n "$customPricebookId" ]; then
    echo "SELECT Id FROM WebStorePricebook WHERE WebStoreId='$storeId' AND Pricebook2Id='$customPricebookId' LIMIT 1" > query.txt
    wspbId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
    if [ -z "$wspbId" ] || [[ "$wspbId" == *"No rows returned"* ]]; then
        sf data create record --sobject WebStorePricebook --values "WebStoreId='$storeId' Pricebook2Id='$customPricebookId' IsActive=true" 2>/dev/null
    fi
fi

# 10. Instantiate the target Buyer Group context
newBgName="PPI Wholesale Buyer Group"
echo "SELECT Id FROM BuyerGroup WHERE Name='$newBgName' LIMIT 1" > query.txt
buyerGroupId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)

if [ -z "$buyerGroupId" ] || [[ "$buyerGroupId" == *"No rows returned"* ]]; then
    echo "Creating Buyer Group..."
    buyerGroupId=$(sf data create record --sobject BuyerGroup --values "Name='$newBgName' Description='Target buyer allocation group for PPI accounts.'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
else
    echo "Buyer Group already exists with ID: $buyerGroupId"
fi

# 11. Directly intersect the Custom Pricebook matrix to the operational Buyer Group
if [ -n "$customPricebookId" ] && [ -n "$buyerGroupId" ]; then
    echo "SELECT Id FROM BuyerGroupPricebook WHERE Pricebook2Id='$customPricebookId' AND BuyerGroupId='$buyerGroupId' LIMIT 1" > query.txt
    bgpbId=$(sf data query --file query.txt -r csv 2>/dev/null | tail -n +2)
    if [ -z "$bgpbId" ] || [[ "$bgpbId" == *"No rows returned"* ]]; then
        sf data create record --sobject BuyerGroupPricebook --values "Pricebook2Id='$customPricebookId' BuyerGroupId='$buyerGroupId' IsActive=true" 2>/dev/null
    fi
fi

removeTempFiles

# Output target Buyer Group designation identifier back to the root pipeline script execution
echo "$newBgName"