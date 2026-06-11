#!/bin/bash
# Handles catalog generation, product injection (Pulleys/Idlers/Drums), and multi-tier pricebook architecture

function removeTempFiles() {
    rm -f query.txt Data.json
}

storeName=$1
storeId=$2

echo "Injecting PPI niche industrial data schema..."

# 1. Instantiate the explicit Product Catalog container for the manufacturing line
catalogId=$(sf data create record --sobject Catalog --values "Name='PPI Main Catalog' IsActive=true" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')

# 2. Map Catalog access context to the current WebStore
sf data create record --sobject WebStoreCatalog --values "WebStoreId='$storeId' CatalogId='$catalogId' ProductCatalogType='Product'"

# 3. Insert physical inventory assets natively with target SKUs
p1=$(sf data create record --sobject Product2 --values "Name='Heavy-Duty Conveyor Pulley' StockKeepingUnit='PPI-PL-HD01' ProductCode='PPI-PL-HD01' IsActive=true Description='Precision engineered industrial conveyor pulley.'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
p2=$(sf data create record --sobject Product2 --values "Name='Steel Troughing Idler 35 Deg' StockKeepingUnit='PPI-ID-ST35' ProductCode='PPI-ID-ST35' IsActive=true Description='High-durability steel conveyor troughing idler.'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')
p3=$(sf data create record --sobject Product2 --values "Name='Motorized Conveyor Drum' StockKeepingUnit='PPI-DR-MZ100' ProductCode='PPI-DR-MZ100' IsActive=true Description='Direct-drive motorized operational conveyor drum.'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')

# 4. Bind inserted Products to the Catalog classification
sf data create record --sobject CatalogProduct --values "CatalogId='$catalogId' Product2Id='$p1'"
sf data create record --sobject CatalogProduct --values "CatalogId='$catalogId' Product2Id='$p2'"
sf data create record --sobject CatalogProduct --values "CatalogId='$catalogId' Product2Id='$p3'"

# 5. Locate Standard Pricebook ID dynamically from the target Sandbox database
echo "SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1" > query.txt
standardPricebookId=$(sf data query --file query.txt -r csv | tail -n +2)

# 6. Seed mandatory Standard Pricebook records (Database constraints mandate this step)
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$standardPricebookId' Product2Id='$p1' UnitPrice=1200.00 IsActive=true"
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$standardPricebookId' Product2Id='$p2' UnitPrice=450.00 IsActive=true"
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$standardPricebookId' Product2Id='$p3' UnitPrice=3100.00 IsActive=true"

# 7. Create Custom Contract/Wholesale B2B Pricebook for store transactions
customPricebookId=$(sf data create record --sobject Pricebook2 --values "Name='PPI Wholesale Pricebook' IsActive=true" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')

# 8. Seed specialized commercial wholesale prices
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$customPricebookId' Product2Id='$p1' UnitPrice=950.00 IsActive=true"
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$customPricebookId' Product2Id='$p2' UnitPrice=380.00 IsActive=true"
sf data create record --sobject PricebookEntry --values "Pricebook2Id='$customPricebookId' Product2Id='$p3' UnitPrice=2700.00 IsActive=true"

# 9. Enable the Custom Pricebook inside the target WebStore storefront
sf data create record --sobject WebStorePricebook --values "WebStoreId='$storeId' Pricebook2Id='$customPricebookId' IsActive=true"

# 10. Instantiate the target Buyer Group context for industrial purchasing accounts
newBgName="PPI Wholesale Buyer Group"
buyerGroupId=$(sf data create record --sobject BuyerGroup --values "Name='$newBgName' Description='Target buyer allocation group for PPI accounts.'" --json | grep -o '"id": "[^"]*' | grep -o '[^"]*$')

# 11. Directly intersect the Custom Pricebook matrix to the operational Buyer Group
sf data create record --sobject BuyerGroupPricebook --values "Pricebook2Id='$customPricebookId' BuyerGroupId='$buyerGroupId' IsActive=true"

removeTempFiles

# Output target Buyer Group designation identifier back to the root pipeline script execution
echo "$newBgName"