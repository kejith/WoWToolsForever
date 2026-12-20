-- WoW Tools Forever item categories: the tree of the auction house's category list (Weapons > One-Handed >
-- Swords, Armor > Cloth > Head, ...), so the price history can browse by category like the auction house does.
-- Blizzard_AuctionHouseUI builds the same tree, but only loads with the auction house; this file mirrors its
-- Forever variant (Camelot/Blizzard_AuctionData.lua) and works anywhere. Names come from the client, so they
-- are in the player's language; a node whose name or class the client does not know is left out.
--
-- A node is { name, parent, children, filters }. A filter is { class, sub?, inv? } and an item belongs to a
-- node when one of its filters (or a child's: filters bubble up to the parents) fits its item class, item
-- subclass and inventory slot, exactly as Blizzard's category filters do.

local _, ns = ...

local categories = {}
ns.categories = categories

-- Inventory slot numbers (Enum.InventoryType) by the equip location the item info gives.
local INVENTORY_TYPE = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5,
    INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10,
    INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15,
    INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17, INVTYPE_BAG = 18, INVTYPE_TABARD = 19, INVTYPE_ROBE = 20,
    INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23, INVTYPE_AMMO = 24,
    INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26, INVTYPE_QUIVER = 27, INVTYPE_RELIC = 28,
}

local SEPARATOR = " > "
local MAX_SUBCLASS = 20 -- when the client cannot list a class's subclasses, ask for the ids up to this one

local function text(value)
    if type(value) == "string" and value ~= "" then return value end
end

local function enum(group, key)
    local values = type(Enum) == "table" and Enum[group]
    if type(values) == "table" then return tonumber(values[key]) end
end

local function className(class)
    return C_Item and C_Item.GetItemClassInfo and text(C_Item.GetItemClassInfo(class))
end

local function subClassName(class, sub)
    return C_Item and C_Item.GetItemSubClassInfo and text((C_Item.GetItemSubClassInfo(class, sub)))
end

local function slotName(equipLoc)
    local slot = INVENTORY_TYPE[equipLoc]
    local name = slot and C_Item and C_Item.GetItemInventorySlotInfo and text(C_Item.GetItemInventorySlotInfo(slot))
    return name or text(_G[equipLoc])
end

-- The subclasses the auction house lists for an item class, in its order.
local function subClasses(class)
    local ok, ids = pcall(function() return C_AuctionHouse and C_AuctionHouse.GetAuctionItemSubClasses(class) end)
    if ok and type(ids) == "table" and #ids > 0 then return ids end
    ids = {}
    for sub = 0, MAX_SUBCLASS do
        if subClassName(class, sub) then ids[#ids + 1] = sub end
    end
    return ids
end

---------------------------------------------------------------------------------------------------
-- Building the tree
---------------------------------------------------------------------------------------------------

local function addNode(parent, roots, name)
    name = text(name)
    if not name then return nil end
    local node = { name = name, parent = parent, children = {}, filters = {} }
    local list = parent and parent.children or roots
    list[#list + 1] = node
    return node
end

-- Adds a filter to a node and, like the auction house, to every parent above it.
local function addFilter(node, class, sub, inv)
    if not (node and class) then return end
    local filter = { class = class, sub = sub, inv = inv }
    while node do
        node.filters[#node.filters + 1] = filter
        node = node.parent
    end
end

local function build()
    local roots = {}
    local function root(globalName, class)
        return addNode(nil, roots, text(_G[globalName]) or (class and className(class)))
    end
    local function group(parent, globalName)
        return parent and addNode(parent, roots, _G[globalName])
    end
    -- A child with a filter; the name is the subclass's, the slot's or an explicit one.
    local function child(parent, class, sub, equipLoc, name)
        if not (parent and class and (sub or equipLoc)) then return nil end
        local inv = equipLoc and INVENTORY_TYPE[equipLoc] or nil
        if not name then
            if equipLoc then name = slotName(equipLoc) else name = subClassName(class, sub) end
        end
        local node = addNode(parent, roots, name)
        addFilter(node, class, sub, inv)
        return node
    end
    local function fromSubClasses(parent, class, skip)
        if not (parent and class) then return end
        for _, sub in ipairs(subClasses(class)) do
            if not (skip and skip[sub]) then child(parent, class, sub) end
        end
    end

    -- Weapons
    local weapon = enum("ItemClass", "Weapon")
    local weapons = root("AUCTION_CATEGORY_WEAPONS", weapon)
    local function weaponGroup(globalName, subs)
        local node = group(weapons, globalName)
        for _, key in ipairs(subs) do child(node, weapon, enum("ItemWeaponSubclass", key)) end
        return node
    end
    weaponGroup("AUCTION_SUBCATEGORY_ONE_HANDED", { "Axe1H", "Mace1H", "Sword1H", "Dagger", "Unarmed", "Wand" })
    weaponGroup("AUCTION_SUBCATEGORY_TWO_HANDED", { "Axe2H", "Mace2H", "Sword2H", "Polearm", "Staff" })
    weaponGroup("AUCTION_SUBCATEGORY_RANGED", { "Bows", "Crossbow", "Guns", "Thrown" })
    local otherWeapons = weaponGroup("AUCTION_SUBCATEGORY_MISCELLANEOUS", { "Fishingpole" })
    addFilter(group(otherWeapons, "AUCTION_SUBCATEGORY_OTHER"), weapon, enum("ItemWeaponSubclass", "Generic"))

    -- Armor: by material, then by slot; a robe counts as a chest piece.
    local armor = enum("ItemClass", "Armor")
    local armors = root("AUCTION_CATEGORY_ARMOR", armor)
    local slots = { "INVTYPE_HEAD", "INVTYPE_SHOULDER", "INVTYPE_CHEST", "INVTYPE_WAIST", "INVTYPE_LEGS",
                    "INVTYPE_FEET", "INVTYPE_WRIST", "INVTYPE_HAND" }
    for _, key in ipairs({ "Plate", "Mail", "Leather", "Cloth" }) do
        local sub = enum("ItemArmorSubclass", key)
        local material = child(armors, armor, sub)
        for _, slot in ipairs(slots) do
            local node = child(material, armor, sub, slot)
            if node and slot == "INVTYPE_CHEST" then addFilter(node, armor, sub, INVENTORY_TYPE.INVTYPE_ROBE) end
        end
    end
    local relics = group(armors, "AUCTION_SUBCATEGORY_RELIC")
    for _, key in ipairs({ "Idol", "Libram", "Totem" }) do child(relics, armor, enum("ItemArmorSubclass", key)) end
    -- Everything that is not worn on a slot of armor: neck, cloak, rings, trinkets, shields, shirts. This
    -- node has no filter of its own, only what is listed below.
    local generic = enum("ItemArmorSubclass", "Generic")
    local otherArmor = generic and addNode(armors, roots, subClassName(armor, generic))
    child(otherArmor, armor, generic, "INVTYPE_NECK")
    child(otherArmor, armor, enum("ItemArmorSubclass", "Cloth"), "INVTYPE_CLOAK", text(_G.AUCTION_SUBCATEGORY_CLOAK))
    for _, slot in ipairs({ "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_HOLDABLE" }) do
        child(otherArmor, armor, generic, slot)
    end
    child(otherArmor, armor, enum("ItemArmorSubclass", "Shield"))
    child(otherArmor, armor, generic, "INVTYPE_BODY")

    -- Containers: bags, quivers and the professions' bags
    local container, quiver = enum("ItemClass", "Container"), enum("ItemClass", "Quiver")
    local containers = root("AUCTION_CATEGORY_CONTAINERS", container)
    local function containerGroup(globalName, class, group_, keys)
        local node = group(containers, globalName)
        for _, key in ipairs(keys) do child(node, class, enum(group_, key)) end
    end
    containerGroup("AUCTION_SUBCATEGORY_STANDARD_CONTAINER", container, "ItemContainerSubclass", { "Bag", "Soul" })
    containerGroup("AUCTION_SUBCATEGORY_AMMO_CONTAINER", quiver, "ItemQuiverSubclass", { "Quiver", "Ammopouch" })
    containerGroup("AUCTION_SUBCATEGORY_REAGENT_CONTAINER", container, "ItemContainerSubclass",
                   { "Herb", "Enchanting", "Engineering", "Mining", "Leatherworking", "Tacklebox", "Cooking", "Reagent" })

    -- Consumables: item enhancements sit in a group after the bandages
    local consumable = enum("ItemClass", "Consumable")
    local consumables = root("AUCTION_CATEGORY_CONSUMABLES", consumable)
    local enhancement = enum("ItemConsumableSubclass", "Itemenhancement")
    local temporary = enum("ItemConsumableSubclass", "ItemenhancementTemporary")
    local bandage = enum("ItemConsumableSubclass", "Bandage")
    if consumables and consumable then
        for _, sub in ipairs(subClasses(consumable)) do
            if sub ~= enhancement and sub ~= temporary then child(consumables, consumable, sub) end
            if sub == bandage then
                local enhance = group(consumables, "AUCTION_SUBCATEGORY_ITEM_ENHANCEMENT")
                child(enhance, consumable, enhancement)
                child(enhance, consumable, temporary)
            end
        end
    end

    local tradegoods = enum("ItemClass", "Tradegoods")
    fromSubClasses(root("AUCTION_CATEGORY_TRADE_GOODS", tradegoods), tradegoods)
    local projectile = enum("ItemClass", "Projectile")
    fromSubClasses(root("AUCTION_CATEGORY_PROJECTILE", projectile), projectile)

    -- Recipes: books last
    local recipe = enum("ItemClass", "Recipe")
    local recipes = root("AUCTION_CATEGORY_RECIPES", recipe)
    local book = enum("ItemRecipeSubclass", "Book")
    fromSubClasses(recipes, recipe, book and { [book] = true })
    if book then child(recipes, recipe, book) end

    local questitem = enum("ItemClass", "Questitem")
    addFilter(root("AUCTION_CATEGORY_QUEST_ITEMS", questitem), questitem)

    local miscellaneous = enum("ItemClass", "Miscellaneous")
    local misc = root("AUCTION_CATEGORY_MISCELLANEOUS", miscellaneous)
    addFilter(misc, miscellaneous)
    fromSubClasses(misc, miscellaneous)

    -- A category nobody can fill is no category: the client lacks its class, subclass or name.
    local function prune(nodes)
        for i = #nodes, 1, -1 do
            prune(nodes[i].children)
            if #nodes[i].filters == 0 then table.remove(nodes, i) end
        end
    end
    prune(roots)
    return roots
end

local tree
-- The top level categories, built once from what the client knows.
function categories.tree()
    if not tree or #tree == 0 then
        local ok, roots = pcall(build)
        tree = ok and roots or {}
    end
    return tree
end

---------------------------------------------------------------------------------------------------
-- Items and categories
---------------------------------------------------------------------------------------------------

local known = {} -- item id -> { class, sub, inv }

local function classify(id)
    local info = known[id]
    if info then return info end
    local ok, _, _, _, equipLoc, _, class, sub = pcall(C_Item.GetItemInfoInstant, id)
    if not (ok and tonumber(class)) then return nil end -- the client does not know the item (yet)
    info = { class = tonumber(class), sub = tonumber(sub), inv = INVENTORY_TYPE[equipLoc] }
    known[id] = info
    return info
end

-- Does the item belong to the category (or to one of its subcategories)?
function categories.matches(node, id)
    local info = node and classify(id)
    if not info then return false end
    for _, filter in ipairs(node.filters) do
        if filter.class == info.class and (filter.sub == nil or filter.sub == info.sub)
           and (filter.inv == nil or filter.inv == info.inv) then
            return true
        end
    end
    return false
end

-- "Armor > Cloth > Head"
function categories.path(node)
    local parts = {}
    while node do
        table.insert(parts, 1, node.name)
        node = node.parent
    end
    return table.concat(parts, SEPARATOR)
end
