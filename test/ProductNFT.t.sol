// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";
import {MarketplaceBase} from "./MarketplaceBase.t.sol";
import {ProductNFT} from "../src/marketplace/ProductNFT.sol";
import {ProductImpact} from "../src/marketplace/ProductImpact.sol";
import {ToKleanCatalog} from "../src/marketplace/ToKleanCatalog.sol";
import {ToKleanMarketplace} from "../src/marketplace/ToKleanMarketplace.sol";
import {ToKleanToken} from "../src/token/ToKleanToken.sol";
import {CircularProductNFT} from "../src/CircularProductNFT.sol";
import {RecyclingIdeaNFT} from "../src/RecyclingIdeaNFT.sol";
import {MaterialType} from "../src/common/Types.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

abstract contract ProductNFTBase is MarketplaceBase {
    string constant NFT_URI = "ipfs://bafyedition";
    uint256 constant KEY = 0xC0DE; // llave de la unidad i = KEY + i

    ProductNFT nft;
    ProductImpact impact;

    function setUp() public virtual override {
        super.setUp();
        (impact, nft) = _deployNft(admin);
    }

    function _deployNft(address admin_) internal returns (ProductImpact i, ProductNFT n) {
        address predicted = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 1);
        i = new ProductImpact(market, predicted, admin_);
        n = new ProductNFT(market, i, admin_);
    }

    function _sign(uint256 pk, uint256 editionId, uint256 unit, address claimer)
        internal
        view
        returns (bytes memory)
    {
        return _signDigest(pk, nft.claimDigest(editionId, unit, claimer));
    }

    function _signDigest(uint256 pk, bytes32 inner) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(pk, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", inner)));
        return abi.encodePacked(r, s, v);
    }

    function _keys(uint256 n) internal pure returns (address[] memory keys) {
        keys = new address[](n);
        for (uint256 i; i < n; ++i) {
            keys[i] = vm.addr(KEY + i);
        }
    }

    function _edition(uint256 listingId, uint32 supply, uint256 ideaId, uint256 passportId) internal {
        vm.startPrank(seller);
        nft.createEdition(listingId, supply, NFT_URI, ideaId, passportId);
        nft.setUnitKeys(listingId, 0, _keys(supply));
        vm.stopPrank();
    }

    function _claim(address who, uint256 editionId, uint256 unit, uint256 orderId) internal {
        bytes memory sig = _sign(KEY + unit, editionId, unit, who);
        vm.prank(who);
        nft.claim(editionId, unit, orderId, sig);
    }

    /// @dev Pide, envía y confirma.
    function _completed(uint256 listingId, uint32 qty) internal returns (uint256 orderId) {
        orderId = _buy(listingId, qty);
        _ship(orderId);
        vm.prank(buyer);
        market.confirmReceived(orderId);
    }

    function _fundRewards(uint256 id, uint256 amount) internal {
        vm.startPrank(admin);
        token.mint(admin, id, amount);
        token.safeTransferFrom(admin, address(nft), id, amount, "");
        vm.stopPrank();
    }

    function _input(uint256 batchId, uint96 grams)
        internal
        pure
        returns (CircularProductNFT.MaterialInput[] memory inputs)
    {
        inputs = new CircularProductNFT.MaterialInput[](1);
        inputs[0] = CircularProductNFT.MaterialInput({batchId: batchId, grams: grams});
    }

    /// @dev Pasaporte certificado con `grams` de PET de un lote nuevo.
    function _passport(address owner_, uint96 grams, uint256 ideaId)
        internal
        returns (uint256 passportId, uint256 batchId)
    {
        batchId = _batchAtManufacturer(grams + 1000);
        vm.prank(manufacturer);
        passportId = products.manufacture(
            owner_, "Banca", grams * 2, _input(batchId, grams), _energy(8000), _smallInput(), ideaId
        );
        vm.prank(verifier);
        products.certify(passportId, true, EV, URI);
    }

    /// @dev Sin emisiones de proceso, para que productos pequeños cumplan los criterios.
    function _smallInput() internal pure returns (CircularProductNFT.ManufacturingInput memory i) {
        i = _input();
        i.processCo2eGrams = 0;
    }

    function _declared(address owner_, uint96 grams) internal returns (uint256 passportId) {
        uint256 batchId;
        (passportId, batchId) = _passport(owner_, grams, 0);
        vm.startPrank(manufacturer);
        impact.declareMaterials(passportId, _input(batchId, grams));
        impact.authorizeMerchant(passportId, seller);
        vm.stopPrank();
    }
}

/// @dev Comprador contrato que intenta reclamar otra vez desde el callback del NFT y del pago.
contract ReentrantBuyer {
    ProductNFT nft;
    ToKleanMarketplace market;
    bytes[2] sigs;
    uint256 edition;
    uint256 order;
    uint256 public attempts;
    uint256 public successes;

    constructor(ProductNFT nft_, ToKleanMarketplace market_, ToKleanToken token_) {
        nft = nft_;
        market = market_;
        token_.setApprovalForAll(address(market_), true);
    }

    function buy(uint256 listingId, uint32 qty, uint256 max) external returns (uint256) {
        order = market.buy(listingId, qty, max);
        market.confirmReceived(order);
        edition = listingId;
        return order;
    }

    function attack(bytes calldata s0, bytes calldata s1) external {
        sigs[0] = s0;
        sigs[1] = s1;
        nft.claim(edition, 0, order, s0);
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4) {
        if (sigs[0].length != 0) {
            for (uint256 u; u < 2; ++u) {
                ++attempts;
                try nft.claim(edition, u, order, sigs[u]) {
                    ++successes;
                } catch {}
            }
        }
        return this.onERC1155Received.selector;
    }
}

contract ProductNFTTest is ProductNFTBase {
    // ------------------------------------------------------------ flujo completo

    function test_FullCycle_IdeaPassportSaleQrImpactAndReward() public {
        vm.prank(alice);
        uint256 ideaId = ideas.proposeIdea("Banca", "mobiliario", keccak256("idea"), URI);
        (uint256 passportId, uint256 batchId) = _passport(manufacturer, 8_000, ideaId);
        vm.startPrank(manufacturer);
        impact.declareMaterials(passportId, _input(batchId, 8_000));
        impact.authorizeMerchant(passportId, seller);
        vm.stopPrank();

        uint256 id = _list(100 ether, 4);
        _edition(id, 4, 0, passportId); // la idea se hereda del pasaporte
        _fundRewards(TKN, 10 ether);
        assertEq(nft.getEdition(id).ideaId, ideaId);
        assertEq(nft.uri(id), NFT_URI);

        uint256 orderId = _completed(id, 2);
        uint256 before = token.balanceOf(buyer, TKN);

        vm.expectEmit(address(impact));
        emit ProductImpact.ImpactCredited(id, buyer, passportId, 0, 2_000, 1_800);
        _claim(buyer, id, 0, orderId);
        _claim(buyer, id, 3, orderId);

        assertEq(nft.balanceOf(buyer, id), 2);
        (uint128 grams, uint128 co2e) = impact.impactOf(buyer);
        assertEq(grams, 4_000); // 2 de 4 fracciones de 8 kg
        assertEq(co2e, 3_600); // PET: 900 g/kg
        // comisión 2 % de 200 = 4; 25 % = 1, repartido entre las 2 unidades
        assertEq(token.balanceOf(buyer, TKN) - before, 1 ether);
        assertEq(nft.getEdition(id).claimed, 2);
    }

    function test_EscrowedPassportListingWorksWithTheCatalog() public {
        uint256 passportId = _declared(seller, 8_000);
        uint256 id = _listProduct(passportId, 10 ether);
        vm.prank(seller);
        vm.expectRevert(ProductImpact.SupplyMustBeOne.selector);
        nft.createEdition(id, 2, NFT_URI, 0, passportId);
        _edition(id, 1, 0, passportId);

        uint256 orderId = _completed(id, 1);
        _claim(buyer, id, 0, orderId);
        (uint128 grams,) = impact.impactOf(buyer);
        assertEq(grams, 8_000);
        assertEq(nft.balanceOf(buyer, id), 1);
    }

    function test_EditionWithoutPassportMintsButCreditsNoImpact() public {
        uint256 id = _list(10 ether, 1);
        _edition(id, 1, 0, 0);
        _claim(buyer, id, 0, _completed(id, 1));
        (uint128 grams, uint128 co2e) = impact.impactOf(buyer);
        assertEq(grams + co2e, 0);
        assertEq(nft.balanceOf(buyer, id), 1);
    }

    function test_SharesAreTransferableButImpactStays() public {
        uint256 passportId = _declared(manufacturer, 8_000);
        uint256 id = _list(10 ether, 1);
        _edition(id, 1, 0, passportId);
        _claim(buyer, id, 0, _completed(id, 1));
        vm.prank(buyer);
        nft.safeTransferFrom(buyer, stranger, id, 1, "");
        assertEq(nft.balanceOf(stranger, id), 1);
        (uint128 theirs,) = impact.impactOf(stranger);
        (uint128 mine,) = impact.impactOf(buyer);
        assertEq(theirs, 0);
        assertEq(mine, 8_000);
    }

    // ------------------------------------------------------------ firma y replay

    function test_RevertWhen_UnitOrOrderIsReused() public {
        uint256 id = _list(10 ether, 3);
        _edition(id, 3, 0, 0);
        uint256 o1 = _completed(id, 1);
        uint256 o2 = _completed(id, 1);
        _claim(buyer, id, 0, o1);

        bytes memory s0 = _sign(KEY, id, 0, buyer);
        bytes memory s1 = _sign(KEY + 1, id, 1, buyer);
        vm.startPrank(buyer);
        vm.expectRevert(ProductNFT.OrderFullyClaimed.selector); // mismo pedido, otra unidad
        nft.claim(id, 1, o1, s1);
        vm.expectRevert(ProductNFT.UnitAlreadyClaimed.selector); // misma unidad, otro pedido
        nft.claim(id, 0, o2, s0);
        nft.claim(id, 1, o2, s1);
        vm.stopPrank();
        assertEq(nft.balanceOf(buyer, id), 2);
    }

    function test_RevertWhen_SignatureIsForAnotherContextOrMalformed() public {
        uint256 id = _list(10 ether, 2);
        _edition(id, 2, 0, 0);
        uint256 orderId = _completed(id, 1);
        address other = address(0xBEEF);

        bytes[8] memory bad;
        bad[0] = _sign(0xBAD, id, 0, buyer); // otra llave
        bad[1] = _sign(KEY, id, 0, stranger); // front-running: firma de otra cuenta
        bad[2] = _sign(KEY, id, 1, buyer); // otra unidad
        bad[3] = _sign(KEY, id + 1, 0, buyer); // otra edición
        bad[4] = _signDigest(KEY, keccak256(abi.encode(block.chainid, other, id, 0, buyer))); // otro contrato
        bad[5] = _signDigest(KEY, keccak256(abi.encode(uint256(1), address(nft), id, 0, buyer))); // otra red
        bad[6] = "";
        bad[7] = new bytes(65);
        for (uint256 i; i < bad.length; ++i) {
            vm.prank(buyer);
            vm.expectRevert(ProductNFT.BadClaimSignature.selector);
            nft.claim(id, 0, orderId, bad[i]);
        }
    }

    function test_FrontRunnerWithoutTheOrderCannotClaim() public {
        uint256 id = _list(10 ether, 1);
        _edition(id, 1, 0, 0);
        uint256 orderId = _completed(id, 1);
        // Ni con el QR en la mano (firma válida para su cuenta) ni copiando la firma del comprador.
        bytes memory own = _sign(KEY, id, 0, stranger);
        bytes memory copied = _sign(KEY, id, 0, buyer);
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotOrderBuyer.selector, orderId));
        nft.claim(id, 0, orderId, own);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotOrderBuyer.selector, orderId));
        nft.claim(id, 0, orderId, copied);
        vm.stopPrank();
        _claim(buyer, id, 0, orderId);
    }

    // ------------------------------------------------------------ estado del pedido

    function _expectNotCompleted(uint256 id, uint256 orderId) internal {
        bytes memory sig = _sign(KEY, id, 0, buyer);
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.OrderNotCompleted.selector, orderId));
        nft.claim(id, 0, orderId, sig);
    }

    function test_RevertWhen_OrderIsNotCompleted() public {
        uint256 id = _list(10 ether, 5);
        _edition(id, 5, 0, 0);

        uint256 paid = _buy(id, 1);
        _expectNotCompleted(id, paid);
        _ship(paid);
        _expectNotCompleted(id, paid);

        vm.prank(seller);
        market.refundBySeller(paid);
        _expectNotCompleted(id, paid);

        uint256 disputed = _buy(id, 1);
        _ship(disputed);
        vm.prank(buyer);
        market.openDispute(disputed, URI);
        _expectNotCompleted(id, disputed);
        vm.prank(arbiter);
        market.resolveDispute(disputed, 0, false, URI);
        _expectNotCompleted(id, disputed);
    }

    function test_RevertWhen_OrderIsOfAnotherListingOrUnknown() public {
        uint256 a = _list(10 ether, 1);
        uint256 b = _list(1 ether, 1);
        _edition(a, 1, 0, 0);
        uint256 orderB = _completed(b, 1);
        bytes memory sig = _sign(KEY, a, 0, buyer);
        vm.startPrank(buyer);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.OrderNotForEdition.selector, orderB));
        nft.claim(a, 0, orderB, sig);
        vm.expectRevert(abi.encodeWithSelector(ToKleanMarketplace.UnknownOrder.selector, 99));
        nft.claim(a, 0, 99, sig);
        // publicación comprada pero sin edición
        vm.expectRevert(ProductNFT.UnknownUnit.selector);
        nft.claim(b, 0, orderB, sig);
        vm.stopPrank();
    }

    function test_ClaimWorksAfterTimeoutReleaseAndWithSuspendedMerchant() public {
        uint256 id = _list(10 ether, 1);
        _edition(id, 1, 0, 0);
        uint256 orderId = _buy(id, 1);
        _ship(orderId);
        vm.warp(block.timestamp + 15 days);
        market.releaseAfterTimeout(orderId);
        vm.prank(merchantAdmin);
        registry.setSuspended(seller, true);
        _claim(buyer, id, 0, orderId);
        assertEq(nft.balanceOf(buyer, id), 1);
    }

    // ------------------------------------------------------------ crear ediciones

    function test_RevertWhen_CreatingEditionsWithoutPermission() public {
        uint256 id = _list(10 ether, 1);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotMerchant.selector, stranger));
        nft.createEdition(id, 1, NFT_URI, 0, 0);

        _approveMerchant(alice);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotSeller.selector, id));
        nft.createEdition(id, 1, NFT_URI, 0, 0);

        vm.startPrank(seller);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalog.UnknownListing.selector, 99));
        nft.createEdition(99, 1, NFT_URI, 0, 0);
        vm.expectRevert(ProductNFT.InvalidSupply.selector);
        nft.createEdition(id, 0, NFT_URI, 0, 0);
        vm.expectRevert(ProductNFT.InvalidUri.selector);
        nft.createEdition(id, 1, "", 0, 0);
        vm.expectRevert(ProductNFT.InvalidUri.selector);
        nft.createEdition(id, 1, string(new bytes(257)), 0, 0);
        nft.createEdition(id, 1, NFT_URI, 0, 0);
        vm.expectRevert(ProductNFT.EditionExists.selector);
        nft.createEdition(id, 1, NFT_URI, 0, 0);
        vm.stopPrank();
    }

    function test_IdeaMustExistAndNotBeRejected() public {
        uint256 id = _list(10 ether, 1);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSignature("ERC721NonexistentToken(uint256)", 7));
        nft.createEdition(id, 1, NFT_URI, 7, 0);

        vm.prank(alice);
        uint256 ideaId = ideas.proposeIdea("Idea", "x", keccak256("i"), URI);
        uint256 snap = vm.snapshotState();
        vm.prank(seller);
        nft.createEdition(id, 1, NFT_URI, ideaId, 0);
        assertEq(nft.getEdition(id).ideaId, ideaId);

        vm.revertToState(snap);
        vm.prank(verifier);
        ideas.review(ideaId, RecyclingIdeaNFT.IdeaStatus.Rejected, EV);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.IdeaRejected.selector, ideaId));
        nft.createEdition(id, 1, NFT_URI, ideaId, 0);
    }

    function test_PassportCannotClaimAnotherIdea() public {
        vm.prank(alice);
        uint256 ideaId = ideas.proposeIdea("Idea", "x", keccak256("i"), URI);
        uint256 passportId = _declared(manufacturer, 8_000); // sin idea
        uint256 id = _list(10 ether, 1);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.IdeaMismatch.selector, passportId, ideaId));
        nft.createEdition(id, 1, NFT_URI, ideaId, passportId);
    }

    function test_UnitKeysAreBoundedAndReplaceableUntilClaimed() public {
        uint256 id = _list(10 ether, 200);
        vm.prank(seller);
        nft.createEdition(id, 150, NFT_URI, 0, 0);

        vm.prank(stranger);
        vm.expectRevert(ProductNFT.NotSeller.selector);
        nft.setUnitKeys(id, 0, _keys(1));

        vm.startPrank(seller);
        vm.expectRevert(ProductNFT.InvalidKeys.selector);
        nft.setUnitKeys(id, 0, _keys(101));
        vm.expectRevert(ProductNFT.InvalidKeys.selector);
        nft.setUnitKeys(id, 0, new address[](0));
        vm.expectRevert(ProductNFT.InvalidKeys.selector);
        nft.setUnitKeys(id, 0, new address[](1)); // llave cero
        vm.expectRevert(ProductNFT.UnknownUnit.selector);
        nft.setUnitKeys(id, 149, _keys(2));
        nft.setUnitKeys(id, 0, _keys(100));
        nft.setUnitKeys(id, 100, _keys(50));
        vm.stopPrank();

        uint256 orderId = _completed(id, 1);
        address[] memory fresh = new address[](1);
        fresh[0] = vm.addr(0xF00);
        vm.prank(seller);
        nft.setUnitKeys(id, 5, fresh); // QR 5 filtrado
        bytes memory old = _sign(KEY + 5, id, 5, buyer);
        bytes memory good = _sign(0xF00, id, 5, buyer);
        vm.startPrank(buyer);
        vm.expectRevert(ProductNFT.BadClaimSignature.selector);
        nft.claim(id, 5, orderId, old);
        nft.claim(id, 5, orderId, good);
        vm.stopPrank();
        vm.prank(seller);
        vm.expectRevert(ProductNFT.UnitAlreadyClaimed.selector);
        nft.setUnitKeys(id, 5, fresh);
    }

    // ------------------------------------------------------------ pasaporte e impacto

    function test_RevertWhen_PassportIsLinkedTwice() public {
        uint256 passportId = _declared(manufacturer, 8_000);
        uint256 a = _list(10 ether, 1);
        uint256 b = _list(10 ether, 1);
        _edition(a, 1, 0, passportId);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportAlreadyLinked.selector, passportId, a));
        nft.createEdition(b, 1, NFT_URI, 0, passportId);
    }

    function test_RevertWhen_PassportIsNotEligible() public {
        uint256 id = _list(10 ether, 1);
        // sin autorización del fabricante
        (uint256 p, uint256 batchId) = _passport(manufacturer, 8_000, 0);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotAuthorized.selector, p, seller));
        nft.createEdition(id, 1, NFT_URI, 0, p);
        // autorizado pero sin materiales declarados
        vm.prank(manufacturer);
        impact.authorizeMerchant(p, seller);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.MaterialsNotDeclared.selector, p));
        nft.createEdition(id, 1, NFT_URI, 0, p);
        // revocado por el auditor
        vm.prank(manufacturer);
        impact.declareMaterials(p, _input(batchId, 8_000));
        vm.prank(verifier);
        products.certify(p, false, EV, URI);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotCertified.selector, p));
        nft.createEdition(id, 1, NFT_URI, 0, p);
        // autorización retirada
        uint256 q = _declared(manufacturer, 8_000);
        vm.prank(manufacturer);
        impact.authorizeMerchant(q, address(0));
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotAuthorized.selector, q, seller));
        nft.createEdition(id, 1, NFT_URI, 0, q);
    }

    function test_RevertWhen_PassportBelongsToSomeoneElseOrOtherListing() public {
        uint256 id = _list(10 ether, 1);
        uint256 sold = _declared(alice, 8_000); // ya es de un tercero
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInCustody.selector, sold));
        nft.createEdition(id, 1, NFT_URI, 0, sold);

        uint256 p = _declared(seller, 8_000);
        uint256 q = _declared(seller, 8_000);
        uint256 listed = _listProduct(p, 10 ether);
        vm.startPrank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInListing.selector, q));
        nft.createEdition(listed, 1, NFT_URI, 0, q);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInCustody.selector, p));
        nft.createEdition(id, 1, NFT_URI, 0, p); // p está en venta en otra publicación
        vm.stopPrank();
    }

    /// @dev M-1 de la auditoría: una publicación cerrada recuerda su pasaporte; no puede vincularlo mientras lo custodia
    ///      el catálogo por la publicación de otra tienda.
    function test_ClosedListingCannotHijackAPassportListedByAnotherStore() public {
        _approveMerchant(manufacturer);
        (uint256 p, uint256 batchId) = _passport(manufacturer, 8_000, 0);
        vm.startPrank(manufacturer);
        impact.declareMaterials(p, _input(batchId, 8_000));
        products.approve(address(catalog), p);
        uint256 old = catalog.createListing(ToKleanCatalog.Kind.Product, TKN, 1 ether, 1, META, true, p);
        catalog.closeListing(old);
        impact.authorizeMerchant(p, seller);
        // tampoco cuando el pasaporte ya volvió a su dueño
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInCustody.selector, p));
        nft.createEdition(old, 1, NFT_URI, 0, p);
        products.transferFrom(manufacturer, seller, p);
        vm.stopPrank();
        uint256 live = _listProduct(p, 100 ether);
        assertEq(products.ownerOf(p), address(catalog));

        vm.prank(manufacturer);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInCustody.selector, p));
        nft.createEdition(old, 1, NFT_URI, 0, p);
        assertEq(impact.editionOfPassport(p), 0);

        _edition(live, 1, 0, p);
        assertEq(impact.editionOfPassport(p), live);
    }

    function test_SoldListingCannotLinkItsPassportAfterwards() public {
        uint256 p = _declared(seller, 8_000);
        uint256 id = _listProduct(p, 10 ether);
        _completed(id, 1);
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.PassportNotInCustody.selector, p));
        nft.createEdition(id, 1, NFT_URI, 0, p);
    }

    /// @dev B-4 de la auditoría: omitir el pasaporte de la publicación no sirve para atribuirle otra idea.
    function test_OmittingTheListedPassportCannotDeclareAForeignIdea() public {
        vm.prank(alice);
        uint256 ideaId = ideas.proposeIdea("ajena", "x", keccak256("z"), URI);
        uint256 p = _declared(seller, 8_000);
        uint256 id = _listProduct(p, 1 ether);
        vm.startPrank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.IdeaMismatch.selector, p, ideaId));
        nft.createEdition(id, 1, NFT_URI, ideaId, 0);
        nft.createEdition(id, 1, NFT_URI, 0, 0); // sin pasaporte ni idea sí
        vm.stopPrank();
        assertEq(nft.getEdition(id).ideaId, 0);
        assertEq(impact.editionOfPassport(p), 0);
    }

    function test_ManufacturerAsMerchantNeedsNoAuthorization() public {
        _approveMerchant(manufacturer);
        (uint256 p, uint256 batchId) = _passport(manufacturer, 8_000, 0);
        vm.startPrank(manufacturer);
        uint256 id = catalog.createListing(ToKleanCatalog.Kind.Product, TKN, 1 ether, 1, META, false, 0);
        impact.declareMaterials(p, _input(batchId, 8_000));
        nft.createEdition(id, 1, NFT_URI, 0, p);
        vm.stopPrank();
        assertEq(impact.editionOfPassport(p), id);
    }

    function test_RevokedPassportStillDeliversTheNftWithoutImpact() public {
        uint256 p = _declared(manufacturer, 8_000);
        uint256 id = _list(10 ether, 1);
        _edition(id, 1, 0, p);
        uint256 orderId = _completed(id, 1);
        vm.prank(verifier);
        products.certify(p, false, EV, URI);
        vm.expectEmit(address(impact));
        emit ProductImpact.ImpactSkipped(id, buyer, p, 0);
        _claim(buyer, id, 0, orderId);
        (uint128 grams,) = impact.impactOf(buyer);
        assertEq(grams, 0);
        assertEq(nft.balanceOf(buyer, id), 1);
    }

    function test_DeclareMaterials_CannotInventMassOrUseForeignBatches() public {
        (uint256 p1, uint256 b1) = _passport(manufacturer, 8_000, 0);
        (uint256 p2, uint256 b2) = _passport(manufacturer, 3_000, 0);

        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotManufacturer.selector, p1));
        impact.declareMaterials(p1, _input(b1, 8_000));

        vm.prank(collector);
        uint256 foreign = batches.registerCollection(MaterialType.Aluminum, 9_000, "x", EV, URI);

        vm.startPrank(manufacturer);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.NotBatchOfManufacturer.selector, foreign));
        impact.declareMaterials(p1, _input(foreign, 8_000));
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.MaterialsMismatch.selector, 7_999, 8_000));
        impact.declareMaterials(p1, _input(b1, 7_999));
        vm.expectRevert(
            abi.encodeWithSelector(ProductImpact.MaterialsMismatch.selector, uint256(0), uint256(8_000))
        );
        impact.declareMaterials(p1, new CircularProductNFT.MaterialInput[](0));
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.BatchOverAttributed.selector, b2));
        impact.declareMaterials(p1, _input(b2, 8_000)); // b2 sólo consumió 3.000

        // atribuir p2 a b1 agota el cupo de b1: p1 ya no puede usar los 8.000
        impact.declareMaterials(p2, _input(b1, 3_000));
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.BatchOverAttributed.selector, b1));
        impact.declareMaterials(p1, _input(b1, 8_000));
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.MaterialsAlreadyDeclared.selector, p2));
        impact.declareMaterials(p2, _input(b2, 3_000));
        vm.stopPrank();
    }

    function test_FactorChangeDoesNotRewriteDeclaredPassports() public {
        uint256 p = _declared(manufacturer, 8_000);
        vm.prank(admin);
        impact.setCo2eFactor(MaterialType.PET, 100);
        (, uint128 co2e) = impact.passportImpact(p);
        assertEq(co2e, 7_200);
        (, uint128 later) = impact.passportImpact(_declared(manufacturer, 8_000));
        assertEq(later, 800);
    }

    function test_OnlyTheNftLinksAndCredits() public {
        vm.startPrank(admin);
        vm.expectRevert(ProductImpact.OnlyNft.selector);
        impact.link(1, seller, 1, 0, 0);
        vm.expectRevert(ProductImpact.OnlyNft.selector);
        impact.credit(admin, 1, 0, 1, 1);
        vm.stopPrank();
    }

    function testFuzz_CreditedImpactNeverExceedsThePassport(uint96 grams, uint32 supply) public {
        grams = uint96(bound(grams, 5_000, 1_000_000));
        supply = uint32(bound(supply, 1, 12));
        uint256 p = _declared(manufacturer, grams);
        uint256 id = _list(1 ether, supply);
        _edition(id, supply, 0, p);
        uint256 orderId = _completed(id, supply);
        for (uint256 u; u < supply; ++u) {
            _claim(buyer, id, u, orderId);
        }
        (uint128 g, uint128 c) = impact.impactOf(buyer);
        (uint128 tg, uint128 tc) = impact.passportImpact(p);
        assertLe(g, tg);
        assertLe(c, tc);
        assertLt(tg - g, supply); // sólo se pierde el redondeo
        assertEq(tg, grams);
    }

    // ------------------------------------------------------------ recompensa

    function test_EmptyFundStillDeliversTheNft() public {
        uint256 id = _list(100 ether, 1);
        _edition(id, 1, 0, 0);
        uint256 orderId = _completed(id, 1);
        vm.expectEmit(address(nft));
        emit ProductNFT.RewardSettled(orderId, buyer, TKN, 0.5 ether, false);
        _claim(buyer, id, 0, orderId);
        assertEq(nft.balanceOf(buyer, id), 1);
    }

    function test_PausedTokenStillDeliversTheNft() public {
        uint256 id = _list(100 ether, 1);
        _edition(id, 1, 0, 0);
        _fundRewards(TKN, 1 ether);
        uint256 orderId = _completed(id, 1);
        vm.prank(admin);
        token.pause();
        _claim(buyer, id, 0, orderId);
        assertEq(nft.balanceOf(buyer, id), 1);
        assertEq(token.balanceOf(address(nft), TKN), 1 ether);
    }

    function test_RewardIsPaidInTheOrderToken() public {
        vm.prank(seller);
        uint256 id = catalog.createListing(ToKleanCatalog.Kind.Product, REC, 100 ether, 1, META, false, 0);
        _edition(id, 1, 0, 0);
        _fundRewards(REC, 1 ether);
        _fundRewards(TKN, 1 ether);
        uint256 orderId = _completed(id, 1);
        uint256 before = token.balanceOf(buyer, REC);
        _claim(buyer, id, 0, orderId);
        assertEq(token.balanceOf(buyer, REC) - before, 0.5 ether);
        assertEq(token.balanceOf(address(nft), TKN), 1 ether);
    }

    function test_RewardUsesTheFeeFixedAtPurchase() public {
        uint256 id = _list(100 ether, 1);
        _edition(id, 1, 0, 0);
        _fundRewards(TKN, 10 ether);
        uint256 orderId = _buy(id, 1);
        vm.prank(admin);
        market.setRates(1000, POR_BPS); // sube después de la compra
        vm.prank(buyer);
        market.confirmReceived(orderId);
        uint256 before = token.balanceOf(buyer, TKN);
        _claim(buyer, id, 0, orderId);
        assertEq(token.balanceOf(buyer, TKN) - before, 0.5 ether);
    }

    /// @dev El reparto cambia a mitad del pedido y aun con el máximo la recompensa queda por debajo de la comisión.
    function testFuzz_RewardOfAnOrderIsBelowItsFee(
        uint128 price,
        uint32 qty,
        uint16 fee,
        uint16 shareA,
        uint16 shareB
    ) public {
        price = uint128(bound(price, 1, 1e24));
        qty = uint32(bound(qty, 1, 10));
        fee = uint16(bound(fee, 0, 1000));
        _fundBuyer(buyer, uint256(price) * qty);
        _fundRewards(TKN, uint256(price) * qty);
        vm.startPrank(admin);
        market.setRates(fee, 0);
        nft.setRewardShare(uint16(bound(shareA, 0, 5000)));
        vm.stopPrank();
        uint256 id = _list(price, qty);
        _edition(id, qty, 0, 0);
        uint256 treasuryBefore = market.claimable(treasury, TKN);
        uint256 orderId = _completed(id, qty);
        uint256 paidFee = market.claimable(treasury, TKN) - treasuryBefore;

        uint256 before = token.balanceOf(buyer, TKN);
        for (uint256 u; u < qty; ++u) {
            if (u == qty / 2) {
                vm.prank(admin);
                nft.setRewardShare(uint16(bound(shareB, 0, 5000)));
            }
            _claim(buyer, id, u, orderId);
        }
        uint256 reward = token.balanceOf(buyer, TKN) - before;
        assertLe(reward, paidFee / 2);
        if (paidFee != 0) assertLt(reward, paidFee);
        else assertEq(reward, 0);
    }

    function test_FundAcceptsOnlyTheProjectToken() public {
        vm.expectRevert(ProductNFT.DirectTransferNotAllowed.selector);
        nft.onERC1155Received(address(this), address(this), TKN, 1, "");

        uint256[] memory ids = new uint256[](2);
        uint256[] memory amounts = new uint256[](2);
        (ids[0], ids[1]) = (TKN, REC);
        (amounts[0], amounts[1]) = (1, 1);
        vm.prank(buyer);
        vm.expectRevert();
        token.safeBatchTransferFrom(buyer, address(nft), ids, amounts, "");

        vm.expectEmit(address(nft));
        emit ProductNFT.FundReceived(buyer, TKN, 5);
        vm.prank(buyer);
        token.safeTransferFrom(buyer, address(nft), TKN, 5, "");
    }

    // ------------------------------------------------------------ reentrada

    function test_ReentrantBuyerCannotClaimTwice() public {
        uint256 id = _list(10 ether, 2);
        _edition(id, 2, 0, 0);
        _fundRewards(TKN, 10 ether);
        ReentrantBuyer evil = new ReentrantBuyer(nft, market, token);
        vm.prank(admin);
        token.mint(address(evil), TKN, 100 ether);
        evil.buy(id, 2, 10 ether);
        evil.attack(_sign(KEY, id, 0, address(evil)), _sign(KEY + 1, id, 1, address(evil)));
        assertEq(evil.attempts(), 4); // desde el mint y desde la recompensa
        assertEq(evil.successes(), 0);
        assertEq(nft.balanceOf(address(evil), id), 1);
        assertEq(token.balanceOf(address(nft), TKN), 10 ether - 0.05 ether);
    }

    // ------------------------------------------------------------ administración

    function test_AdminFunctionsAreRestrictedAndCapped() public {
        bytes memory denied = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, bytes32(0)
        );
        vm.startPrank(stranger);
        vm.expectRevert(denied);
        nft.setRewardShare(1);
        vm.expectRevert(denied);
        nft.withdrawFund(stranger, TKN, 1);
        vm.expectRevert(denied);
        impact.setCo2eFactor(MaterialType.PET, 1);
        vm.expectRevert();
        nft.pause();
        vm.stopPrank();

        _fundRewards(TKN, 3 ether);
        vm.startPrank(admin);
        vm.expectRevert(ProductNFT.ValueTooHigh.selector);
        nft.setRewardShare(5001);
        vm.expectRevert(abi.encodeWithSelector(ProductImpact.FactorTooHigh.selector, 10_001));
        impact.setCo2eFactor(MaterialType.PET, 10_001);
        vm.expectEmit(address(nft));
        emit ProductNFT.FundWithdrawn(admin, TKN, 3 ether);
        nft.withdrawFund(admin, TKN, 3 ether);
        vm.stopPrank();
        assertEq(token.balanceOf(address(nft), TKN), 0);
    }

    function test_PauseBlocksCreateAndClaimButNotTransfers() public {
        uint256 id = _list(10 ether, 2);
        _edition(id, 2, 0, 0);
        uint256 orderId = _completed(id, 2);
        _claim(buyer, id, 0, orderId);
        uint256 other = _list(10 ether, 1);
        vm.prank(admin);
        nft.pause();
        bytes memory sig = _sign(KEY + 1, id, 1, buyer);
        vm.prank(buyer);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        nft.claim(id, 1, orderId, sig);
        vm.prank(seller);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        nft.createEdition(other, 1, NFT_URI, 0, 0);
        vm.prank(buyer);
        nft.safeTransferFrom(buyer, stranger, id, 1, "");
        vm.prank(admin);
        nft.unpause();
        vm.prank(buyer);
        nft.claim(id, 1, orderId, sig);
    }

    function test_DeployerHasNoRolesAndWrongPairIsRejected() public {
        assertTrue(nft.hasRole(0, admin) && nft.hasRole(nft.PAUSER_ROLE(), admin) && impact.hasRole(0, admin));
        assertFalse(nft.hasRole(0, address(this)) || nft.hasRole(nft.PAUSER_ROLE(), address(this)));
        assertFalse(impact.hasRole(0, address(this)));
        vm.expectRevert(ProductNFT.WrongImpact.selector);
        new ProductNFT(market, impact, admin);
        vm.expectRevert(ProductImpact.ZeroAddress.selector);
        new ProductImpact(market, address(0), admin);
    }

    /// @dev Medido el 2026-12-25 en Sepolia: ~1.625 de gas por byte de runtime (constructor incluido), tope 16,78 M.
    function test_DeployedSizeFitsTheGasBudget() public view {
        assertLt(address(nft).code.length, 10_000, "ProductNFT");
        assertLt(address(impact).code.length, 10_000, "ProductImpact");
    }
}

// ---------------------------------------------------------------- invariantes

/// @dev Compra, reclama y revoca al azar, y lleva la cuenta de lo pagado por cada pedido.
contract ProductNFTHandler is Test {
    ProductNFT nft;
    ToKleanMarketplace market;
    ToKleanToken token;
    address admin;
    address[] buyers;
    uint256[] listings;
    uint256[] public orders;
    mapping(uint256 orderId => uint256) public rewardOf;
    mapping(uint256 editionId => uint256) public claims;
    uint256 public rewarded;

    constructor(
        ProductNFT nft_,
        ToKleanMarketplace market_,
        ToKleanToken token_,
        address admin_,
        address[] memory b,
        uint256[] memory l
    ) {
        (nft, market, token, admin, buyers, listings) = (nft_, market_, token_, admin_, b, l);
    }

    function orderCount() external view returns (uint256) {
        return orders.length;
    }

    function buy(uint256 a, uint256 l, uint32 qty, bool complete) external {
        address who = buyers[a % buyers.length];
        vm.startPrank(who);
        try market.buy(listings[l % listings.length], uint32(bound(qty, 1, 4)), type(uint256).max) returns (
            uint256 id
        ) {
            if (complete) market.confirmReceived(id);
            orders.push(id);
        } catch {}
        vm.stopPrank();
    }

    /// @dev `honest` false: reclama quien toque, con el pedido que toque.
    function claim(uint256 o, uint256 unit, uint256 a, bool honest) external {
        if (orders.length == 0) return;
        uint256 orderId = orders[o % orders.length];
        ToKleanMarketplace.Order memory ord = market.getOrder(orderId);
        address who = honest ? ord.buyer : buyers[a % buyers.length];
        unit = unit % 12;
        bytes32 h = keccak256(
            abi.encodePacked("\x19Ethereum Signed Message:\n32", nft.claimDigest(ord.listingId, unit, who))
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(0xC0DE + unit, h);
        uint256 before = token.balanceOf(who, ord.paymentId);
        vm.prank(who);
        try nft.claim(ord.listingId, unit, orderId, abi.encodePacked(r, s, v)) {
            uint256 got = token.balanceOf(who, ord.paymentId) - before;
            rewardOf[orderId] += got;
            rewarded += got;
            claims[ord.listingId] += 1;
        } catch {}
    }

    function setShare(uint16 bps) external {
        vm.prank(admin);
        nft.setRewardShare(uint16(bound(bps, 0, 5000)));
    }
}

contract ProductNFTInvariantTest is StdInvariant, ProductNFTBase {
    ProductNFTHandler handler;
    address[] buyers;
    uint256[] listings;
    uint256[] passports;

    function setUp() public virtual override {
        super.setUp();
        buyers.push(buyer);
        buyers.push(makeAddr("buyer2"));
        _fundBuyer(buyers[1], 1_000 ether);
        for (uint256 i; i < 2; ++i) {
            passports.push(_declared(manufacturer, 10_007));
            listings.push(_list(3 ether + 7, 20));
            _edition(listings[i], 12, 0, passports[i]);
        }
        _fundRewards(TKN, 0.2 ether); // se agota a mitad de camino
        handler = new ProductNFTHandler(nft, market, token, admin, buyers, listings);
        targetContract(address(handler));
    }

    function invariant_RewardPerOrderIsBelowItsFee() public view {
        for (uint256 i; i < handler.orderCount(); ++i) {
            uint256 id = handler.orders(i);
            ToKleanMarketplace.Order memory o = market.getOrder(id);
            assertLe(handler.rewardOf(id), o.amount * o.feeBps / 10_000 / 2);
            assertLe(nft.claimedOfOrder(id), o.qty);
        }
        assertEq(token.balanceOf(address(nft), TKN), 0.2 ether - handler.rewarded());
    }

    function invariant_ImpactAndSupplyAreBounded() public view {
        uint256 maxG;
        uint256 maxC;
        for (uint256 i; i < listings.length; ++i) {
            ProductNFT.Edition memory e = nft.getEdition(listings[i]);
            assertLe(e.claimed, e.supply);
            assertEq(e.claimed, handler.claims(listings[i]));
            assertEq(nft.balanceOf(buyers[0], listings[i]) + nft.balanceOf(buyers[1], listings[i]), e.claimed);
            (uint128 g, uint128 c) = impact.passportImpact(passports[i]);
            maxG += g;
            maxC += c;
        }
        (uint128 g0, uint128 c0) = impact.impactOf(buyers[0]);
        (uint128 g1, uint128 c1) = impact.impactOf(buyers[1]);
        assertLe(uint256(g0) + g1, maxG);
        assertLe(uint256(c0) + c1, maxC);
    }

    /// @dev Si el handler no lograra reclamar, los invariantes pasarían en vacío.
    function test_HandlerReachesClaimsAndRewards() public {
        handler.buy(0, 0, 2, true);
        handler.claim(0, 3, 0, true);
        handler.claim(0, 4, 1, false); // cuenta ajena
        handler.claim(0, 3, 0, true); // repetido
        assertEq(handler.claims(listings[0]), 1);
        assertGt(handler.rewarded(), 0);
    }
}
