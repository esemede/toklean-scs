// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {MarketplaceV2Base} from "./BaseV2.t.sol";
import {ToKleanCatalog} from "../../src/marketplace/ToKleanCatalog.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {ToKleanMerchantRegistry} from "../../src/marketplace/ToKleanMerchantRegistry.sol";
import {LivingProduct, IProductPassport} from "../../src/marketplace/LivingProduct.sol";
import {CircularProductNFT} from "../../src/CircularProductNFT.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";

/// @dev Comprador sin `onERC721Received`: no puede bloquear el cobro del vendedor.
contract BuyerWithoutReceiver {
    function buy(ToKleanMarketplace market, uint256 listingId, uint128 price) external returns (uint256) {
        market.token().setApprovalForAll(address(market), true);
        return market.buy(listingId, 1, price);
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return this.onERC1155Received.selector;
    }
}

contract ToKleanCatalogV2Test is MarketplaceV2Base {
    LivingProduct living;
    uint256 constant MAKER_KEY = 0xA11CF;

    function setUp() public virtual override {
        super.setUp();
        living = new LivingProduct(IProductPassport(address(products)));
        vm.prank(admin);
        catalog.setLiving(address(living));
    }

    function _register(uint256 passportId, uint256 pk) internal {
        address key = vm.addr(pk);
        vm.prank(manufacturer);
        living.register(passportId, key, "ipfs://living");
    }

    function _claim(uint256 pk, uint256 passportId, address who) internal {
        bytes32 digest = keccak256(
            abi.encodePacked("\x19Ethereum Signed Message:\n32", living.claimDigest(passportId, who))
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        vm.prank(who);
        living.claim(passportId, abi.encodePacked(r, s, v));
    }

    function _sell(uint256 listingId) internal {
        uint256 orderId = _buy(listingId, 1);
        _ship(orderId);
        vm.prank(buyer);
        market.confirmReceived(orderId);
    }

    // ------------------------------------------------------------------ destino del pasaporte

    function test_RegisteredUnitGoesToLiving() public {
        uint256 passportId = _certifiedProduct(seller);
        _register(passportId, 0xA11CE);
        uint256 id = _listProduct(passportId, 10 ether);
        assertTrue(catalogV2.deliversToLiving(id));
        _sell(id);
        assertEq(products.ownerOf(passportId), address(living));
        _claim(0xA11CE, passportId, buyer);
        assertEq(living.balanceOf(buyer, passportId), 90);
    }

    function test_UnregisteredUnitGoesToBuyer() public {
        uint256 passportId = _certifiedProduct(seller);
        uint256 id = _listProduct(passportId, 10 ether);
        assertFalse(catalogV2.deliversToLiving(id));
        _sell(id);
        assertEq(products.ownerOf(passportId), buyer);
    }

    function test_RegisteringAfterListingDoesNotRedirectThePassport() public {
        uint256 passportId = _certifiedProduct(seller);
        uint256 id = _listProduct(passportId, 10 ether);
        uint256 orderId = _buy(id, 1);
        _register(passportId, MAKER_KEY); // entre la compra y la entrega
        vm.prank(buyer);
        market.confirmReceived(orderId);

        assertEq(products.ownerOf(passportId), buyer);
        bytes32 digest = keccak256(
            abi.encodePacked("\x19Ethereum Signed Message:\n32", living.claimDigest(passportId, manufacturer))
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(MAKER_KEY, digest);
        vm.prank(manufacturer);
        vm.expectRevert(abi.encodeWithSelector(LivingProduct.NotSoldYet.selector, passportId));
        living.claim(passportId, abi.encodePacked(r, s, v));
    }

    /// @dev Al cerrar y volver a publicar se decide de nuevo, por publicación.
    function test_RelistingAfterRegisteringGoesToLiving() public {
        uint256 passportId = _certifiedProduct(seller);
        uint256 first = _listProduct(passportId, 10 ether);
        vm.prank(seller);
        catalog.closeListing(first);
        _register(passportId, 0xA11CE);
        uint256 second = _listProduct(passportId, 10 ether);
        assertFalse(catalogV2.deliversToLiving(first));
        assertTrue(catalogV2.deliversToLiving(second));
    }

    function test_DisputeDeliversToTheDestinationFixedAtListing() public {
        uint256 direct = _certifiedProduct(seller);
        uint256 toLiving = _certifiedProduct(seller);
        _register(toLiving, 0xA11CE);
        uint256[2] memory passports = [direct, toLiving];
        address[2] memory expected = [buyer, address(living)];
        for (uint256 i; i < 2; ++i) {
            uint256 orderId = _buy(_listProduct(passports[i], 10 ether), 1);
            _ship(orderId);
            vm.prank(buyer);
            market.openDispute(orderId, "ipfs://r");
            vm.prank(arbiter);
            market.resolveDispute(orderId, 5_000, true, "ipfs://x");
            assertEq(products.ownerOf(passports[i]), expected[i]);
        }
    }

    function test_WithoutLivingEverythingGoesToBuyer() public {
        ToKleanCatalogV2 plain = new ToKleanCatalogV2(products, registry, admin);
        vm.prank(admin);
        plain.setMarketplace(address(this)); // hace de marketplace
        uint256 passportId = _certifiedProduct(seller);
        _register(passportId, 0xA11CE);
        vm.startPrank(seller);
        products.approve(address(plain), passportId);
        uint256 id = plain.createListing(
            ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, true, passportId, false
        );
        vm.stopPrank();
        // configurar `living` después no cambia el destino ya fijado
        vm.prank(admin);
        plain.setLiving(address(living));
        plain.reserve(id, 1, 1 ether, buyer);
        plain.finish(id, 1, buyer, ToKleanCatalogV2.Outcome.Deliver);
        assertEq(products.ownerOf(passportId), buyer);
    }

    function test_BuyerContractWithoutReceiverCannotBlockPayment() public {
        BuyerWithoutReceiver c = new BuyerWithoutReceiver();
        vm.prank(admin);
        token.mint(address(c), TKN, 10 ether);
        uint256 passportId = _certifiedProduct(seller);
        uint256 id = _listProduct(passportId, 10 ether);
        uint256 orderId = c.buy(market, id, 10 ether);
        _ship(orderId);
        skip(14 days);
        market.releaseAfterTimeout(orderId);
        assertEq(products.ownerOf(passportId), address(c));
        assertEq(market.claimable(seller, TKN), 9.8 ether);
    }

    // ------------------------------------------------------------------ stock esperado

    function test_RevertWhen_StockChangedBeforeEdit() public {
        uint256 id = _list(10 ether, 10);
        _buy(id, 3);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.StockChanged.selector, uint32(10), uint32(7)));
        catalogV2.updateListing(id, 12 ether, 10, 20, "ipfs://otra");
        ToKleanCatalog.Listing memory l = catalog.getListing(id);
        assertEq(l.stock, 7);
        assertEq(l.price, 10 ether);
        assertEq(l.metadataHash, keccak256(bytes(META)));
    }

    function test_RefundAfterEditReturnsRealUnits() public {
        uint256 id = _list(10 ether, 10);
        uint256[3] memory orders = [_buy(id, 1), _buy(id, 1), _buy(id, 1)];
        vm.prank(seller);
        catalogV2.updateListing(id, 10 ether, 7, 8, META);
        for (uint256 i; i < 3; ++i) {
            vm.prank(seller);
            market.refundBySeller(orders[i]);
        }
        assertEq(catalog.getListing(id).stock, 11);
    }

    function test_LinkedProductStockCannotChange() public {
        uint256 id = _listProduct(_certifiedProduct(seller), 10 ether);
        vm.startPrank(seller);
        vm.expectRevert(ToKleanCatalogV2.ProductStockMustBeOne.selector);
        catalogV2.updateListing(id, 10 ether, 1, 2, META);
        catalogV2.updateListing(id, 9 ether, 1, 1, META);
        vm.stopPrank();
        // vendido (stock 0): ni con el stock esperado correcto se puede reponer
        uint256 orderId = _buy(id, 1);
        vm.startPrank(seller);
        vm.expectRevert(ToKleanCatalogV2.ProductStockMustBeOne.selector);
        catalogV2.updateListing(id, 9 ether, 0, 1, META);
        market.refundBySeller(orderId);
        vm.stopPrank();
        assertEq(catalog.getListing(id).stock, 1);
    }

    function testFuzz_EditNeverOverwritesUnseenSales(uint32 stock, uint32 sold, uint32 newStock) public {
        stock = uint32(bound(stock, 1, 50));
        sold = uint32(bound(sold, 1, stock));
        newStock = uint32(bound(newStock, 0, catalogV2.MAX_STOCK()));
        uint256 id = _list(1 ether, stock);
        _buy(id, sold);
        vm.startPrank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.StockChanged.selector, stock, stock - sold));
        catalogV2.updateListing(id, 1 ether, stock, newStock, META);
        catalogV2.updateListing(id, 1 ether, stock - sold, newStock, META);
        vm.stopPrank();
        assertEq(catalog.getListing(id).stock, newStock);
    }

    function test_StockIsCapped() public {
        uint32 max = catalogV2.MAX_STOCK();
        bytes memory tooHigh = abi.encodeWithSelector(ToKleanCatalogV2.StockTooHigh.selector, max + 1);
        vm.startPrank(seller);
        vm.expectRevert(tooHigh);
        catalogV2.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1 ether, max + 1, META, false, 0, false);
        uint256 id =
            catalogV2.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1 ether, max, META, false, 0, false);
        vm.expectRevert(tooHigh);
        catalogV2.updateListing(id, 1 ether, max, max + 1, META);
        vm.stopPrank();
    }

    /// @dev Con cualquier edición posterior a la compra, el comprador recupera su pago.
    function testFuzz_RefundNeverDependsOnDeclaredStock(uint32 stock, uint32 qty, uint32 edited) public {
        uint32 max = catalogV2.MAX_STOCK();
        stock = uint32(bound(stock, 1, max));
        qty = uint32(bound(qty, 1, stock < 1000 ? stock : 1000));
        edited = uint32(bound(edited, 0, max));
        uint256 id = _list(1 ether, stock);
        uint256 orderId = _buy(id, qty);
        vm.prank(seller);
        catalogV2.updateListing(id, 1 ether, stock - qty, edited, META);
        skip(7 days);
        vm.prank(buyer);
        market.refundUnshipped(orderId);
        assertEq(market.claimable(buyer, TKN), uint256(qty) * 1 ether);
        assertEq(catalog.getListing(id).stock, uint256(edited) + qty);
    }

    /// @dev Aun con el contador en su máximo, reponer satura en vez de revertir.
    function test_RestockSaturates() public {
        ToKleanCatalogV2 plain = new ToKleanCatalogV2(products, registry, admin);
        vm.prank(admin);
        plain.setMarketplace(address(this)); // hace de marketplace
        vm.prank(seller);
        uint256 id = plain.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1, 1, META, false, 0, false);
        plain.reserve(id, 1, 1, buyer);
        plain.finish(id, type(uint32).max, buyer, ToKleanCatalogV2.Outcome.Restock);
        assertEq(plain.getListing(id).stock, type(uint32).max);
        plain.reserve(id, 1, 1, buyer);
        plain.finish(id, type(uint32).max, buyer, ToKleanCatalogV2.Outcome.Restock);
        assertEq(plain.getListing(id).stock, type(uint32).max);
    }

    // ------------------------------------------------------------------ destino esperado

    function test_RevertWhen_PassportDestinationIsNotTheExpected() public {
        uint256 passportId = _certifiedProduct(seller);
        vm.prank(seller);
        products.approve(address(catalog), passportId);

        _expectDestination(passportId, true, false); // sin registrar: va al comprador
        _register(passportId, 0xA11CE);
        _expectDestination(passportId, false, true); // registrada entretanto
        assertEq(products.ownerOf(passportId), seller);

        vm.prank(seller);
        uint256 id = catalogV2.createListing(
            ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, true, passportId, true
        );
        assertTrue(catalogV2.deliversToLiving(id));
    }

    function _expectDestination(uint256 passportId, bool expected, bool actual) internal {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.PassportDestinationChanged.selector, actual));
        catalogV2.createListing(
            ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, true, passportId, expected
        );
    }

    function test_RevertWhen_DestinationExpectedWithoutProduct() public {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.PassportDestinationChanged.selector, false));
        catalogV2.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, false, 0, true);
    }

    // ------------------------------------------------------------------ entrega pendiente

    function test_PausedPassportsDoNotDelayPayment() public {
        uint256 passportId = _certifiedProduct(seller);
        uint256 id = _listProduct(passportId, 10 ether);
        uint256 orderId = _buy(id, 1);
        vm.prank(admin);
        products.pause();
        vm.prank(buyer);
        market.confirmReceived(orderId);

        assertEq(market.claimable(seller, TKN), 9.8 ether);
        assertEq(catalogV2.pendingDelivery(id), buyer);
        assertEq(products.ownerOf(passportId), address(catalog));
        // el vendedor no puede recuperar lo ya vendido
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.ListingClosed.selector, id));
        catalog.closeListing(id);
        // sigue en pausa: no se pierde la entrega pendiente
        vm.expectRevert();
        catalogV2.completeDelivery(id);
        assertEq(catalogV2.pendingDelivery(id), buyer);

        vm.prank(admin);
        products.unpause();
        vm.prank(stranger); // cualquiera la completa; el destinatario ya está fijado
        catalogV2.completeDelivery(id);
        assertEq(products.ownerOf(passportId), buyer);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.NoPendingDelivery.selector, id));
        catalogV2.completeDelivery(id);
    }

    function test_PendingDeliveryToLivingKeepsItsDestination() public {
        uint256 passportId = _certifiedProduct(seller);
        _register(passportId, 0xA11CE);
        uint256 id = _listProduct(passportId, 10 ether);
        uint256 orderId = _buy(id, 1);
        vm.prank(admin);
        products.pause();
        vm.prank(buyer);
        market.confirmReceived(orderId);
        vm.prank(admin);
        products.unpause();
        catalogV2.completeDelivery(id);
        _claim(0xA11CE, passportId, buyer);
        assertEq(living.balanceOf(buyer, passportId), 90);
    }

    // ------------------------------------------------------------------ constructor y configuración

    function test_RevertWhen_LivingUsesOtherPassports() public {
        ToKleanCatalogV2 plain = new ToKleanCatalogV2(products, registry, admin);
        LivingProduct other = new LivingProduct(IProductPassport(address(ideas)));
        vm.startPrank(admin);
        vm.expectRevert(ToKleanCatalogV2.LivingMismatch.selector);
        plain.setLiving(address(other));
        plain.setLiving(address(living));
        vm.stopPrank();
        assertEq(plain.living(), address(living));
    }

    function test_ConstructorValidationsV2() public {
        vm.expectRevert(ToKleanCatalogV2.ZeroAddress.selector);
        new ToKleanCatalogV2(products, registry, address(0));
        vm.expectRevert(ToKleanCatalogV2.ZeroAddress.selector);
        new ToKleanCatalogV2(products, ToKleanMerchantRegistry(address(0)), admin);
        ToKleanCatalogV2 plain = new ToKleanCatalogV2(CircularProductNFT(address(0)), registry, admin);
        vm.prank(seller);
        vm.expectRevert(ToKleanCatalogV2.ProductsNotConfigured.selector);
        plain.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, true, 1, false);
    }
}
