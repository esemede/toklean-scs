// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ToKleanToken} from "../../src/token/ToKleanToken.sol";
import {OpenSellerRegistry} from "../../src/v2/OpenSellerRegistry.sol";
import {P2PEscrow} from "../../src/v2/P2PEscrow.sol";
import {ISellerStatus} from "../../src/v2/interfaces/ISellerStatus.sol";

abstract contract P2PBase is Test {
    address admin = makeAddr("admin");
    address arbiter = makeAddr("arbiter");
    address escalation = makeAddr("escalation");
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address stranger = makeAddr("stranger");

    uint256 constant TKLN = 1;
    uint96 constant PRICE = 1_000_000; // 1.000 pesos por TKLN
    uint32 constant WINDOW = 1 hours;
    uint256 constant START = 1_750_000_000;
    bytes32 constant PAYOUT = keccak256("sal|cuenta simulada");
    bytes32 constant RECEIPT = keccak256("sal|comprobante simulado");
    string constant RULING = "toklean:acta/1";

    ToKleanToken token;
    OpenSellerRegistry registry;
    P2PEscrow p2p;

    function setUp() public virtual {
        vm.warp(START);
        token = new ToKleanToken(admin, 0);
        registry = new OpenSellerRegistry(admin);
        p2p = new P2PEscrow(token, ISellerStatus(address(registry)), admin, arbiter, escalation);
        bytes32 minter = token.MINTER_ROLE();
        vm.prank(admin);
        token.grantRole(minter, admin);
        _fund(seller, 1_000 ether);
    }

    function _fund(address who, uint256 amount) internal {
        vm.prank(admin);
        token.mint(who, TKLN, amount);
        vm.prank(who);
        token.setApprovalForAll(address(p2p), true);
    }

    function _sell(uint128 amount) internal returns (uint256) {
        vm.prank(seller);
        return p2p.createOffer(P2PEscrow.Side.Sell, amount, PRICE, 1_000, 200_000, WINDOW, PAYOUT);
    }

    function _buyOffer(uint128 amount) internal returns (uint256) {
        vm.prank(buyer);
        return p2p.createOffer(P2PEscrow.Side.Buy, amount, PRICE, 1_000, 200_000, WINDOW, 0);
    }

    /// @dev Operación de 30 TKLN sobre una oferta de venta de 100.
    function _trade() internal returns (uint256 offerId, uint256 tradeId) {
        offerId = _sell(100 ether);
        vm.prank(buyer);
        tradeId = p2p.takeOffer(offerId, 30_000, 30_000 * 1e15, 0);
    }

    function _paid() internal returns (uint256 offerId, uint256 tradeId) {
        (offerId, tradeId) = _trade();
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
    }

    function _disputed() internal returns (uint256 offerId, uint256 tradeId) {
        (offerId, tradeId) = _paid();
        vm.prank(seller);
        p2p.openDispute(tradeId);
    }

    /// @dev Disputa en la que el árbitro ya puede fallar.
    function _ripe() internal returns (uint256 offerId, uint256 tradeId) {
        (offerId, tradeId) = _disputed();
        skip(48 hours);
    }

    function _assertStatus(uint256 tradeId, P2PEscrow.TradeStatus expected) internal view {
        assertEq(uint8(p2p.getTrade(tradeId).status), uint8(expected));
    }

    function _held() internal view returns (uint256) {
        return token.balanceOf(address(p2p), TKLN);
    }
}

/// @dev Comprador que intenta reentrar al recibir los TKLN, o que los rechaza.
contract HostileWallet {
    P2PEscrow p2p;
    bool public reject = true;
    uint256 public blocked;
    uint256 public offerId;

    constructor(P2PEscrow p2p_) {
        p2p = p2p_;
    }

    function setReject(bool reject_) external {
        reject = reject_;
    }

    function setOffer(uint256 offerId_) external {
        offerId = offerId_;
    }

    function take(uint256 id, uint64 clp) external returns (uint256) {
        return p2p.takeOffer(id, clp, uint256(clp) * 1e15, 0);
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4) {
        require(!reject, "no tokens");
        try p2p.withdraw(address(this)) {}
        catch {
            ++blocked;
        }
        try p2p.takeOffer(offerId, 1_000, 1_000 * 1e15, 0) {}
        catch {
            ++blocked;
        }
        return this.onERC1155Received.selector;
    }
}

contract P2PEscrowTest is P2PBase {
    // ------------------------------------------------------------------ despliegue

    /// @dev Auditoría H11: lista de permitidas; una red principal nueva queda fuera sin tocar el código.
    function test_OnlySepoliaAndLocalAreAllowed() public {
        uint256[14] memory ids =
            [uint256(1), 10, 56, 137, 8453, 42161, 43114, 100, 324, 42220, 59144, 534352, 130, 146];
        ISellerStatus r = ISellerStatus(address(registry));
        for (uint256 i; i < ids.length; ++i) {
            vm.chainId(ids[i]);
            vm.expectRevert(abi.encodeWithSelector(P2PEscrow.MainnetNotAllowed.selector, ids[i]));
            new P2PEscrow(token, r, admin, arbiter, escalation);
        }
        vm.chainId(11155111);
        new P2PEscrow(token, r, admin, arbiter, escalation);
        vm.chainId(31337);
        new P2PEscrow(token, r, admin, arbiter, escalation);
    }

    function test_RevertWhen_InvalidConstructor() public {
        ISellerStatus r = ISellerStatus(address(registry));
        vm.expectRevert(P2PEscrow.ZeroAddress.selector);
        new P2PEscrow(ToKleanToken(address(0)), r, admin, arbiter, escalation);
        vm.expectRevert(P2PEscrow.ZeroAddress.selector);
        new P2PEscrow(token, ISellerStatus(address(0)), admin, arbiter, escalation);
        vm.expectRevert(P2PEscrow.ZeroAddress.selector);
        new P2PEscrow(token, r, address(0), arbiter, escalation);
        vm.expectRevert(P2PEscrow.ZeroAddress.selector);
        new P2PEscrow(token, r, admin, address(0), escalation);
        vm.expectRevert(P2PEscrow.ZeroAddress.selector);
        new P2PEscrow(token, r, admin, arbiter, address(0));
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        new P2PEscrow(token, r, admin, arbiter, arbiter);
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        new P2PEscrow(token, r, admin, admin, escalation);
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        new P2PEscrow(token, r, admin, arbiter, admin);
    }

    /// @dev Límite del diseño: 9.000 bytes de runtime (en Sepolia, 8.902 B costaron 14,9 M de gas de 16,78 M).
    function test_DeployedSizeFitsTheGasBudget() public view {
        assertLe(address(p2p).code.length, 9_000);
    }

    // ------------------------------------------------------------------ ofertas

    function test_CreateSellOfferDeposits() public {
        vm.expectEmit(address(p2p));
        emit P2PEscrow.OfferCreated(1, seller, P2PEscrow.Side.Sell, 100 ether);
        uint256 id = _sell(100 ether);
        assertEq(id, 1);
        assertEq(p2p.offerCount(), 1);
        assertEq(_held(), 100 ether);
        P2PEscrow.Offer memory o = p2p.getOffer(id);
        assertEq(o.maker, seller);
        assertEq(uint8(o.side), uint8(P2PEscrow.Side.Sell));
        assertEq(uint8(o.status), uint8(P2PEscrow.OfferStatus.Active));
        assertEq(o.remaining, 100 ether);
        assertEq(o.priceMilli, PRICE);
        assertEq(o.minClp, 1_000);
        assertEq(o.maxClp, 200_000);
        assertEq(o.paymentWindow, WINDOW);
        assertEq(o.payoutCommitment, PAYOUT);
    }

    function test_BuyOfferDepositsNothingAndTakerBecomesSeller() public {
        uint256 id = _buyOffer(100 ether);
        assertEq(_held(), 0);
        vm.prank(seller);
        uint256 tradeId = p2p.takeOffer(id, 30_000, 30_000 * 1e15, PAYOUT);
        assertEq(_held(), 30 ether);
        P2PEscrow.Trade memory t = p2p.getTrade(tradeId);
        assertEq(t.buyer, buyer);
        assertEq(t.seller, seller);
        assertEq(t.payoutCommitment, PAYOUT);
        assertEq(p2p.getOffer(id).remaining, 70 ether);
        assertEq(p2p.openTrades(buyer), 1);

        // Cancelar devuelve los TKLN a quien los puso y el monto vuelve a estar disponible
        vm.prank(buyer);
        p2p.cancelTrade(tradeId);
        assertEq(p2p.claimable(seller), 30 ether);
        assertEq(p2p.getOffer(id).remaining, 100 ether);
        // ... y cerrarla no acredita nada
        vm.prank(buyer);
        p2p.closeOffer(id);
        assertEq(p2p.claimable(buyer), 0);
        assertEq(p2p.getOffer(id).remaining, 0);
    }

    function _create(P2PEscrow.Side side, uint128 amount, uint96 price, uint64 min, uint64 max, uint32 win)
        internal
    {
        p2p.createOffer(side, amount, price, min, max, win, side == P2PEscrow.Side.Sell ? PAYOUT : bytes32(0));
    }

    function test_RevertWhen_InvalidOfferTerms() public {
        P2PEscrow.Side s = P2PEscrow.Side.Sell;
        vm.startPrank(seller);
        vm.expectRevert(P2PEscrow.ZeroAmount.selector);
        _create(s, 0, PRICE, 1_000, 2_000, WINDOW);
        vm.expectRevert(P2PEscrow.ZeroAmount.selector);
        _create(s, 1 ether, 0, 1_000, 2_000, WINDOW);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        _create(s, 1 ether, PRICE, 0, 2_000, WINDOW);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        _create(s, 1 ether, PRICE, 2_001, 2_000, WINDOW);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        _create(s, 1 ether, PRICE, 1_000, 200_001, WINDOW);
        vm.expectRevert(P2PEscrow.InvalidWindow.selector);
        _create(s, 1 ether, PRICE, 1_000, 2_000, 30 minutes - 1);
        vm.expectRevert(P2PEscrow.InvalidWindow.selector);
        _create(s, 1 ether, PRICE, 1_000, 2_000, 24 hours + 1);
        _create(s, 1 ether, PRICE, 1_000, 1_000, 30 minutes);
        _create(s, 1 ether, PRICE, 1_000, 200_000, 24 hours);
    }

    function test_RevertWhen_CommitmentIsMissingOrMisplaced() public {
        vm.startPrank(seller);
        vm.expectRevert(P2PEscrow.InvalidCommitment.selector);
        p2p.createOffer(P2PEscrow.Side.Sell, 1 ether, PRICE, 1_000, 2_000, WINDOW, 0);
        vm.expectRevert(P2PEscrow.InvalidCommitment.selector);
        p2p.createOffer(P2PEscrow.Side.Buy, 1 ether, PRICE, 1_000, 2_000, WINDOW, PAYOUT);
        vm.stopPrank();

        uint256 sellId = _sell(100 ether);
        uint256 buyId = _buyOffer(100 ether);
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.InvalidCommitment.selector);
        p2p.takeOffer(sellId, 1_000, 1_000 * 1e15, PAYOUT);
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.InvalidCommitment.selector);
        p2p.takeOffer(buyId, 1_000, 1_000 * 1e15, 0);
    }

    function test_RevertWhen_SellingWithoutBalance() public {
        vm.prank(seller);
        vm.expectRevert();
        p2p.createOffer(P2PEscrow.Side.Sell, 1_001 ether, PRICE, 1_000, 2_000, WINDOW, PAYOUT);
        assertEq(p2p.offerCount(), 0);
    }

    // ------------------------------------------------------------------ tomar

    function test_PartialFills() public {
        (uint256 id, uint256 first) = _trade();
        vm.prank(stranger);
        vm.expectEmit(address(p2p));
        emit P2PEscrow.TradeOpened(2, id, stranger, seller, 20 ether);
        uint256 second = p2p.takeOffer(id, 20_000, 20_000 * 1e15, 0);
        assertEq(p2p.getTrade(first).tkln, 30 ether);
        P2PEscrow.Trade memory t = p2p.getTrade(second);
        assertEq(t.tkln, 20 ether);
        assertEq(t.clp, 20_000);
        assertEq(t.offerId, id);
        assertEq(t.deadline, START + WINDOW);
        assertEq(t.payoutCommitment, PAYOUT, "el de la oferta");
        assertEq(p2p.getOffer(id).remaining, 50 ether);
        assertEq(p2p.tradeCount(), 2);
        assertEq(_held(), 100 ether);
    }

    function test_RevertWhen_AmountExceedsOffer() public {
        uint256 id = _sell(100 ether);
        vm.startPrank(buyer);
        vm.expectRevert(P2PEscrow.InsufficientOffer.selector);
        p2p.takeOffer(id, 100_001, 100_001 * 1e15, 0);
        p2p.takeOffer(id, 100_000, 100_000 * 1e15, 0);
        vm.expectRevert(P2PEscrow.InsufficientOffer.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
    }

    /// @dev Con un precio de 0,001 pesos el monto no cabe en uint128: debe revertir, no truncarse.
    function test_RevertWhen_HugeAmountsDoNotTruncate() public {
        vm.prank(admin);
        p2p.setLimits(type(uint64).max, 3);
        vm.prank(seller);
        uint256 id = p2p.createOffer(P2PEscrow.Side.Sell, 1 ether, 1, 1, type(uint64).max, WINDOW, PAYOUT);
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.InsufficientOffer.selector);
        p2p.takeOffer(id, type(uint64).max, uint256(type(uint64).max) * 1e21, 0);
    }

    function test_RevertWhen_PriceRoundsToZeroTkln() public {
        vm.prank(seller);
        uint256 id =
            p2p.createOffer(P2PEscrow.Side.Sell, 1 ether, type(uint96).max, 1, 200_000, WINDOW, PAYOUT);
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.ZeroAmount.selector);
        p2p.takeOffer(id, 1, 0, 0);
    }

    /// @dev Auditoría H5: tras una reorganización el mismo id puede ser otra oferta, con un precio 1.000 veces peor.
    function test_RevertWhen_AmountIsNotTheExpected() public {
        vm.prank(buyer);
        uint256 id = p2p.createOffer(P2PEscrow.Side.Buy, 1_000 ether, PRICE / 1_000, 1, 200_000, WINDOW, 0);
        vm.startPrank(seller);
        vm.expectRevert(P2PEscrow.UnexpectedAmount.selector);
        p2p.takeOffer(id, 1_000, 1 ether, PAYOUT);
        vm.expectRevert(P2PEscrow.UnexpectedAmount.selector);
        p2p.takeOffer(id, 1_000, 1_000 ether + 1, PAYOUT);
        assertEq(_held(), 0);
        p2p.takeOffer(id, 1_000, 1_000 ether, PAYOUT);
    }

    function test_RevertWhen_SelfTradeOrUnknownOffer() public {
        uint256 id = _sell(100 ether);
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.SelfTrade.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.expectRevert(P2PEscrow.UnknownOffer.selector);
        p2p.takeOffer(0, 1_000, 1_000 * 1e15, 0);
        vm.expectRevert(P2PEscrow.UnknownOffer.selector);
        p2p.getOffer(2);
        vm.expectRevert(P2PEscrow.UnknownTrade.selector);
        p2p.getTrade(1);
    }

    function test_RevertWhen_AmountOutsideLimits() public {
        uint256 id = _sell(1_000 ether);
        vm.startPrank(buyer);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        p2p.takeOffer(id, 999, 999 * 1e15, 0);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        p2p.takeOffer(id, 200_001, 200_001 * 1e15, 0);
        p2p.takeOffer(id, 200_000, 200_000 * 1e15, 0);
    }

    function test_SuspendedWalletsCannotCreateNorTrade() public {
        uint256 id = _sell(100 ether);
        vm.prank(admin);
        registry.setSuspended(stranger, true, "ipfs://r");
        vm.startPrank(stranger);
        vm.expectRevert(P2PEscrow.AccountSuspended.selector);
        p2p.createOffer(P2PEscrow.Side.Buy, 1 ether, PRICE, 1_000, 2_000, WINDOW, 0);
        vm.expectRevert(P2PEscrow.AccountSuspended.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.stopPrank();

        vm.prank(buyer);
        uint256 tradeId = p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.prank(admin);
        registry.setSuspended(seller, true, "ipfs://r");
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.AccountSuspended.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);

        // Lo ya abierto sigue, y el suspendido recupera lo suyo
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        vm.startPrank(seller);
        p2p.release(tradeId);
        p2p.closeOffer(id);
        p2p.withdraw(seller);
        assertEq(token.balanceOf(seller, TKLN), 999 ether);
    }

    // ------------------------------------------------------------------ pausar y cerrar ofertas

    function test_PauseResumeAndCloseOffer() public {
        (uint256 id, uint256 tradeId) = _trade();
        vm.prank(stranger);
        p2p.takeOffer(id, 20_000, 20_000 * 1e15, 0);

        vm.startPrank(seller);
        vm.expectEmit(address(p2p));
        emit P2PEscrow.OfferStatusChanged(id, P2PEscrow.OfferStatus.Paused);
        p2p.setOfferPaused(id, true);
        vm.stopPrank();
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.OfferNotAvailable.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);

        vm.startPrank(seller);
        p2p.setOfferPaused(id, false);
        p2p.closeOffer(id);
        assertEq(p2p.claimable(seller), 50 ether);
        vm.expectRevert(P2PEscrow.OfferNotAvailable.selector);
        p2p.closeOffer(id);
        vm.expectRevert(P2PEscrow.OfferNotAvailable.selector);
        p2p.setOfferPaused(id, false);
        vm.stopPrank();
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.OfferNotAvailable.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);

        // La operación abierta continúa
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        vm.prank(seller);
        p2p.release(tradeId);
        assertEq(p2p.claimable(buyer), 30 ether);
    }

    function test_RevertWhen_NotTheMakerManagesOffer() public {
        uint256 id = _sell(1 ether);
        vm.startPrank(stranger);
        vm.expectRevert(P2PEscrow.NotMaker.selector);
        p2p.setOfferPaused(id, true);
        vm.expectRevert(P2PEscrow.NotMaker.selector);
        p2p.closeOffer(id);
    }

    // ------------------------------------------------------------------ pago y liberación

    function test_MarkPaidMovesNothing() public {
        (, uint256 tradeId) = _trade();
        vm.expectEmit(address(p2p));
        emit P2PEscrow.TradeStatusChanged(tradeId, P2PEscrow.TradeStatus.Paid, buyer);
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        _assertStatus(tradeId, P2PEscrow.TradeStatus.Paid);
        assertEq(p2p.getTrade(tradeId).receiptCommitment, RECEIPT);
        assertEq(_held(), 100 ether);
        assertEq(p2p.claimable(buyer), 0);
        assertEq(p2p.openTrades(buyer), 1, "declarar el pago no libera el cupo");
    }

    function test_MarkPaidWorksAfterDeadlineIfNotCancelled() public {
        (, uint256 tradeId) = _trade();
        skip(2 days);
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.cancelExpired(tradeId);
    }

    function test_RevertWhen_InvalidMarkPaid() public {
        (, uint256 tradeId) = _trade();
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.NotBuyer.selector);
        p2p.markPaid(tradeId, RECEIPT);
        vm.startPrank(buyer);
        vm.expectRevert(P2PEscrow.InvalidCommitment.selector);
        p2p.markPaid(tradeId, 0);
        p2p.markPaid(tradeId, RECEIPT);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.markPaid(tradeId, RECEIPT);
    }

    function test_ReleaseFromEveryOpenStatus() public {
        (uint256 id, uint256 tradeId) = _trade();
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.NotSeller.selector);
        p2p.release(tradeId);
        vm.prank(seller);
        p2p.release(tradeId); // sin pago declarado
        assertEq(p2p.openTrades(buyer), 0);

        vm.startPrank(buyer);
        uint256 second = p2p.takeOffer(id, 10_000, 10_000 * 1e15, 0);
        p2p.markPaid(second, RECEIPT);
        uint256 third = p2p.takeOffer(id, 10_000, 10_000 * 1e15, 0);
        p2p.markPaid(third, RECEIPT);
        p2p.openDispute(third);
        vm.stopPrank();
        vm.startPrank(seller);
        p2p.release(second);
        p2p.release(third);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.release(third);
        vm.stopPrank();
        assertEq(p2p.claimable(buyer), 50 ether);
        p2p.withdraw(buyer); // cualquiera lo ejecuta, siempre hacia su dueño
        assertEq(token.balanceOf(buyer, TKLN), 50 ether);
    }

    /// @dev Ningún plazo entrega los TKLN una vez declarado el pago.
    function test_TimeNeverMovesAPaidTrade() public {
        (, uint256 tradeId) = _paid();
        skip(30 days);
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.cancelExpired(tradeId);
        vm.prank(escalation);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        _assertStatus(tradeId, P2PEscrow.TradeStatus.Paid);
        assertEq(_held(), 100 ether);
    }

    // ------------------------------------------------------------------ cancelar

    function test_ExpiredReturnsToOffer() public {
        (uint256 id, uint256 tradeId) = _trade();
        vm.warp(START + WINDOW + 30 minutes - 1);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.cancelExpired(tradeId);
        vm.warp(START + WINDOW + 30 minutes);
        vm.prank(stranger);
        p2p.cancelExpired(tradeId);
        _assertStatus(tradeId, P2PEscrow.TradeStatus.Cancelled);
        assertEq(p2p.getOffer(id).remaining, 100 ether);
        assertEq(p2p.openTrades(buyer), 0);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.cancelExpired(tradeId);
    }

    /// @dev Auditoría H7: quien pagó a tiempo y lo declara un segundo tarde no pierde la operación.
    function test_GraceLetsALateDeclarationIn() public {
        (, uint256 tradeId) = _trade();
        vm.warp(START + WINDOW);
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.cancelExpired(tradeId);
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        skip(1 days);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.cancelExpired(tradeId);
    }

    /// @dev Auditoría H10: tomar y dejar vencer no agota la oferta de compra de otro.
    function test_ExpiredTradesRestoreBuyOffer() public {
        uint256 id = _buyOffer(600 ether);
        vm.startPrank(seller);
        for (uint256 i; i < 3; ++i) {
            p2p.takeOffer(id, 200_000, 200_000 * 1e15, PAYOUT);
        }
        vm.stopPrank();
        assertEq(p2p.getOffer(id).remaining, 0);
        skip(WINDOW + 30 minutes);
        p2p.cancelExpired(1);
        p2p.cancelExpired(2);
        assertEq(p2p.getOffer(id).remaining, 400 ether);
        vm.prank(buyer);
        p2p.closeOffer(id);
        p2p.cancelExpired(3);
        assertEq(p2p.getOffer(id).remaining, 0, "cerrada: no se repone");
        assertEq(p2p.claimable(seller), 600 ether);
        assertEq(p2p.claimable(buyer), 0);
        assertEq(_held(), 600 ether);
    }

    function test_CancelReturnsToPausedOffer() public {
        (uint256 id, uint256 tradeId) = _trade();
        vm.prank(seller);
        p2p.setOfferPaused(id, true);
        vm.prank(buyer);
        p2p.cancelTrade(tradeId);
        assertEq(p2p.getOffer(id).remaining, 100 ether);
    }

    function test_CancelOnClosedOfferCreditsSeller() public {
        (uint256 id, uint256 tradeId) = _trade();
        vm.prank(seller);
        p2p.closeOffer(id);
        vm.prank(buyer);
        p2p.cancelTrade(tradeId);
        assertEq(p2p.claimable(seller), 100 ether);
        assertEq(p2p.getOffer(id).remaining, 0);
    }

    function test_BuyerGivesUpWhilePaidOrDisputed() public {
        (uint256 id, uint256 tradeId) = _paid();
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.NotBuyer.selector);
        p2p.cancelTrade(tradeId);
        vm.prank(buyer);
        p2p.cancelTrade(tradeId);
        vm.startPrank(buyer);
        uint256 second = p2p.takeOffer(id, 30_000, 30_000 * 1e15, 0);
        p2p.markPaid(second, RECEIPT);
        p2p.openDispute(second);
        p2p.cancelTrade(second);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.cancelTrade(second);
        vm.stopPrank();
        assertEq(p2p.getOffer(id).remaining, 100 ether);
        assertEq(p2p.openTrades(buyer), 0);
    }

    // ------------------------------------------------------------------ disputas

    function test_DisputeOnlyByPartiesAndOnlyWhenPaid() public {
        (, uint256 tradeId) = _trade();
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.openDispute(tradeId);
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        vm.prank(stranger);
        vm.expectRevert(P2PEscrow.NotParty.selector);
        p2p.openDispute(tradeId);
        vm.prank(seller);
        p2p.openDispute(tradeId);
        assertEq(p2p.getTrade(tradeId).deadline, START + 14 days);
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.openDispute(tradeId);
    }

    function test_ResolveSplits() public {
        (, uint256 tradeId) = _ripe();
        vm.expectEmit(address(p2p));
        emit P2PEscrow.TradeStatusChanged(tradeId, P2PEscrow.TradeStatus.Resolved, arbiter);
        vm.expectEmit(address(p2p));
        emit P2PEscrow.DisputeResolved(tradeId, 6_000, RULING);
        vm.prank(arbiter);
        p2p.resolve(tradeId, 6_000, RULING);
        assertEq(p2p.claimable(buyer), 18 ether);
        assertEq(p2p.claimable(seller), 12 ether);
        vm.prank(arbiter);
        vm.expectRevert(P2PEscrow.InvalidTradeStatus.selector);
        p2p.resolve(tradeId, 6_000, RULING);
    }

    function test_ResolveFakeReceiptReturnsAllToSeller() public {
        (, uint256 tradeId) = _ripe();
        vm.prank(arbiter);
        p2p.resolve(tradeId, 0, RULING);
        assertEq(p2p.claimable(seller), 30 ether);
        assertEq(p2p.claimable(buyer), 0);
    }

    function test_RevertWhen_InvalidResolution() public {
        (, uint256 tradeId) = _ripe();
        bytes32 role = p2p.ARBITER_ROLE();
        vm.prank(admin);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, admin, role)
        );
        p2p.resolve(tradeId, 0, RULING);
        vm.startPrank(arbiter);
        vm.expectRevert(P2PEscrow.InvalidBps.selector);
        p2p.resolve(tradeId, 10_001, RULING);
        vm.expectRevert(P2PEscrow.InvalidUri.selector);
        p2p.resolve(tradeId, 0, "");
        vm.expectRevert(P2PEscrow.InvalidUri.selector);
        p2p.resolve(tradeId, 0, string(new bytes(257)));
    }

    function test_RevertWhen_ArbiterIsParty() public {
        (, uint256 tradeId) = _disputed();
        bytes32 role = p2p.ARBITER_ROLE();
        bytes32 esc = p2p.ESCALATION_ROLE();
        vm.startPrank(admin);
        p2p.grantRole(role, buyer);
        p2p.grantRole(esc, seller);
        vm.stopPrank();
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.ArbiterIsParty.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        skip(15 days);
        vm.prank(seller);
        vm.expectRevert(P2PEscrow.ArbiterIsParty.selector);
        p2p.resolve(tradeId, 0, RULING);
    }

    function test_EscalationOnlyAfter14Days() public {
        (, uint256 tradeId) = _disputed();
        vm.warp(START + 14 days - 1);
        vm.prank(escalation);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.resolve(tradeId, 5_000, RULING);
        vm.warp(START + 14 days);
        vm.prank(escalation);
        p2p.resolve(tradeId, 5_000, RULING);
        assertEq(p2p.claimable(buyer), 15 ether);
    }

    /// @dev Auditoría H2: un árbitro coludido vaciaba una oferta en un solo bloque, sin plazo de respuesta.
    function test_ArbiterWaits48Hours() public {
        (, uint256 tradeId) = _disputed();
        vm.prank(arbiter);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        vm.warp(START + 48 hours - 1);
        vm.prank(arbiter);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        vm.warp(START + 48 hours);
        vm.prank(arbiter);
        p2p.resolve(tradeId, 10_000, RULING);
        assertEq(p2p.claimable(buyer), 30 ether);
    }

    /// @dev Auditoría H2: el admin no decide una disputa nombrando a otra cuenta ni cambiando roles en el acto.
    function test_AdminCannotSkipWaitsBySwappingRoles() public {
        (, uint256 tradeId) = _ripe();
        bytes32 arb = p2p.ARBITER_ROLE();
        bytes32 esc = p2p.ESCALATION_ROLE();
        vm.startPrank(admin);
        p2p.revokeRole(esc, escalation);
        p2p.grantRole(arb, escalation);
        p2p.grantRole(arb, admin);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        vm.stopPrank();
        assertEq(p2p.rulesFrom(escalation), START + 48 hours + 14 days);
        vm.warp(START + 48 hours + 14 days - 1);
        vm.prank(escalation);
        vm.expectRevert(P2PEscrow.TooEarly.selector);
        p2p.resolve(tradeId, 10_000, RULING);
        // El árbitro original no espera, y el nuevo termina pudiendo: una clave perdida no bloquea las disputas
        vm.warp(START + 48 hours + 14 days);
        vm.prank(escalation);
        p2p.resolve(tradeId, 0, RULING);
        _assertStatus(tradeId, P2PEscrow.TradeStatus.Resolved);
    }

    function test_ArbiterStillResolvesAfterEscalationDelay() public {
        (, uint256 tradeId) = _disputed();
        skip(60 days);
        vm.prank(arbiter);
        p2p.resolve(tradeId, 10_000, RULING);
        assertEq(p2p.claimable(buyer), 30 ether);
    }

    function test_ArbiterAndEscalationAreExclusive() public {
        bytes32 arb = p2p.ARBITER_ROLE();
        bytes32 esc = p2p.ESCALATION_ROLE();
        bytes32 pauser = p2p.PAUSER_ROLE();
        vm.startPrank(admin);
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        p2p.grantRole(esc, arbiter);
        vm.expectRevert(P2PEscrow.RoleConflict.selector);
        p2p.grantRole(arb, escalation);
        // Cambiar de función sí se puede, dejando antes la otra; y el resto de roles no se ve afectado
        p2p.revokeRole(arb, arbiter);
        p2p.grantRole(esc, arbiter);
        p2p.grantRole(pauser, arbiter);
        p2p.grantRole(0, arbiter);
        assertTrue(p2p.hasRole(esc, arbiter) && p2p.hasRole(pauser, arbiter) && p2p.hasRole(0, arbiter));
        assertFalse(p2p.hasRole(arb, admin) || p2p.hasRole(esc, admin), "el admin no arbitra");
    }

    // ------------------------------------------------------------------ límites

    /// @dev Auditoría H1: declarar pagos falsos ya no permite retener ofertas enteras.
    function test_QuotaIsFreedOnlyWhenTradesEnd() public {
        uint256 id = _sell(100 ether);
        vm.startPrank(buyer);
        for (uint256 i; i < 5; ++i) {
            p2p.markPaid(p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0), RECEIPT);
        }
        p2p.openDispute(1);
        vm.expectRevert(P2PEscrow.TooManyOpenTrades.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        p2p.cancelTrade(1); // en disputa
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.expectRevert(P2PEscrow.TooManyOpenTrades.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.stopPrank();
        vm.prank(seller);
        p2p.release(2);
        assertEq(p2p.openTrades(buyer), 4);
        vm.prank(stranger); // el límite es por comprador
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
    }

    /// @dev En una oferta de compra el cupo es del creador, que es quien debe pagar.
    function test_UnpaidLimitAppliesToBuyOfferMaker() public {
        uint256 id = _buyOffer(100 ether);
        vm.startPrank(seller);
        for (uint256 i; i < 5; ++i) {
            p2p.takeOffer(id, 1_000, 1_000 * 1e15, PAYOUT);
        }
        vm.expectRevert(P2PEscrow.TooManyOpenTrades.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, PAYOUT);
        assertEq(p2p.openTrades(seller), 0);
    }

    function test_LimitsAreAdjustableWithoutTouchingOpenTrades() public {
        (uint256 id, uint256 tradeId) = _trade();
        bytes32 role = p2p.PARAMETERS_ROLE();
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, role)
        );
        p2p.setLimits(1, 1);
        vm.startPrank(admin);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        p2p.setLimits(0, 1);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector);
        p2p.setLimits(1, 0);
        p2p.setLimits(20_000, 1);
        vm.stopPrank();

        vm.prank(stranger);
        vm.expectRevert(P2PEscrow.InvalidLimits.selector); // el máximo nuevo manda sobre el de la oferta
        p2p.takeOffer(id, 20_001, 20_001 * 1e15, 0);
        vm.prank(buyer);
        vm.expectRevert(P2PEscrow.TooManyOpenTrades.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);
        vm.prank(buyer);
        p2p.markPaid(tradeId, RECEIPT);
        vm.prank(seller);
        p2p.release(tradeId);
        assertEq(p2p.claimable(buyer), 30 ether);
    }

    // ------------------------------------------------------------------ retiros, tokens y reentrada

    function test_RejectingWalletOnlyHurtsItself() public {
        HostileWallet hostile = new HostileWallet(p2p);
        uint256 id = _sell(100 ether);
        uint256 tradeId = hostile.take(id, 30_000);
        vm.prank(seller);
        p2p.release(tradeId);
        _assertStatus(tradeId, P2PEscrow.TradeStatus.Released);
        vm.expectRevert();
        p2p.withdraw(address(hostile));
        assertEq(p2p.claimable(address(hostile)), 30 ether, "no pierde su saldo");

        vm.prank(seller);
        p2p.closeOffer(id);
        p2p.withdraw(seller);
        assertEq(token.balanceOf(seller, TKLN), 970 ether);
    }

    function test_ReentrancyOnWithdrawIsBlocked() public {
        HostileWallet hostile = new HostileWallet(p2p);
        uint256 id = _sell(100 ether);
        uint256 tradeId = hostile.take(id, 30_000);
        vm.prank(seller);
        p2p.release(tradeId);
        hostile.setReject(false);
        hostile.setOffer(id);
        p2p.withdraw(address(hostile));
        assertEq(hostile.blocked(), 2);
        assertEq(token.balanceOf(address(hostile), TKLN), 30 ether);
        assertEq(_held(), 70 ether);
        assertEq(p2p.tradeCount(), 1);
        vm.expectRevert(P2PEscrow.NothingToWithdraw.selector);
        p2p.withdraw(address(hostile));
    }

    function test_RevertWhen_TokensAreSentDirectly() public {
        vm.startPrank(seller);
        vm.expectRevert();
        token.safeTransferFrom(seller, address(p2p), TKLN, 1 ether, "");
        uint256[] memory ids = new uint256[](1);
        ids[0] = TKLN;
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 1 ether;
        vm.expectRevert();
        token.safeBatchTransferFrom(seller, address(p2p), ids, amounts, "");
        vm.stopPrank();
        vm.prank(admin);
        vm.expectRevert();
        token.mint(address(p2p), TKLN, 1 ether);
        vm.expectRevert(P2PEscrow.DirectTransferNotAllowed.selector);
        p2p.onERC1155Received(address(p2p), seller, TKLN, 1, "");
        assertEq(_held(), 0);
    }

    // ------------------------------------------------------------------ pausa global

    function test_PauseBlocksOnlyCreatingAndTaking() public {
        (uint256 id, uint256 a) = _trade();
        vm.startPrank(buyer);
        uint256 b = p2p.takeOffer(id, 10_000, 10_000 * 1e15, 0);
        uint256 c = p2p.takeOffer(id, 10_000, 10_000 * 1e15, 0);
        vm.stopPrank();
        vm.prank(stranger);
        uint256 e = p2p.takeOffer(id, 10_000, 10_000 * 1e15, 0);
        vm.prank(admin);
        p2p.pause();

        vm.prank(seller);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        p2p.createOffer(P2PEscrow.Side.Sell, 1 ether, PRICE, 1_000, 2_000, WINDOW, PAYOUT);
        vm.prank(stranger);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        p2p.takeOffer(id, 1_000, 1_000 * 1e15, 0);

        vm.startPrank(buyer);
        p2p.markPaid(a, RECEIPT);
        p2p.markPaid(b, RECEIPT);
        p2p.openDispute(b);
        p2p.cancelTrade(c);
        vm.stopPrank();
        vm.prank(seller);
        p2p.release(a);
        skip(48 hours);
        vm.prank(arbiter);
        p2p.resolve(b, 5_000, RULING);
        p2p.cancelExpired(e);
        vm.startPrank(seller);
        p2p.setOfferPaused(id, true);
        p2p.closeOffer(id);
        vm.stopPrank();
        p2p.withdraw(seller);
        p2p.withdraw(buyer);
        assertEq(_held(), 0);
        assertEq(token.balanceOf(buyer, TKLN), 35 ether);

        bytes32 role = p2p.PAUSER_ROLE();
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, role)
        );
        p2p.unpause();
        vm.prank(admin);
        p2p.unpause();
        _sell(1 ether);
    }

    /// @dev La pausa del token detiene los retiros, pero no pierde saldos.
    function test_TokenPauseOnlyDelaysWithdrawals() public {
        (, uint256 tradeId) = _paid();
        vm.prank(admin);
        token.pause();
        vm.prank(seller);
        p2p.release(tradeId);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        p2p.withdraw(buyer);
        vm.prank(admin);
        token.unpause();
        p2p.withdraw(buyer);
        assertEq(token.balanceOf(buyer, TKLN), 30 ether);
    }

    // ------------------------------------------------------------------ fuzz

    /// @dev El redondeo nunca entrega de más: el comprador recibe a lo sumo lo que pagan sus pesos, y pierde < 1 wei.
    function testFuzz_TakeRoundsDown(uint64 clp, uint96 price, uint128 amount) public {
        price = uint96(bound(price, 1, 1e12));
        clp = uint64(bound(clp, 1, 200_000));
        amount = uint128(bound(amount, 1, type(uint128).max / 2));
        _fund(seller, amount);
        vm.prank(seller);
        uint256 id = p2p.createOffer(P2PEscrow.Side.Sell, amount, price, 1, 200_000, WINDOW, PAYOUT);
        uint256 expected = uint256(clp) * 1e21 / price;
        vm.prank(buyer);
        if (expected > amount) {
            vm.expectRevert(P2PEscrow.InsufficientOffer.selector);
            p2p.takeOffer(id, clp, uint256(clp) * 1e21 / price, 0);
            return;
        }
        uint256 tradeId = p2p.takeOffer(id, clp, uint256(clp) * 1e21 / price, 0);
        uint256 tkln = p2p.getTrade(tradeId).tkln;
        assertLe(tkln * price, uint256(clp) * 1e21);
        assertGt((tkln + 1) * price, uint256(clp) * 1e21);
        assertEq(p2p.getOffer(id).remaining + tkln, amount);
    }

    function testFuzz_ResolutionConservesTkln(uint64 clp, uint96 price, uint256 bps) public {
        price = uint96(bound(price, 1e3, 1e12));
        clp = uint64(bound(clp, 1, 200_000));
        bps = bound(bps, 0, 10_000);
        uint128 tkln = uint128(uint256(clp) * 1e21 / price);
        _fund(seller, tkln);
        vm.prank(seller);
        uint256 id = p2p.createOffer(P2PEscrow.Side.Sell, tkln, price, 1, 200_000, WINDOW, PAYOUT);
        vm.startPrank(buyer);
        uint256 tradeId = p2p.takeOffer(id, clp, uint256(clp) * 1e21 / price, 0);
        p2p.markPaid(tradeId, RECEIPT);
        p2p.openDispute(tradeId);
        vm.stopPrank();
        skip(48 hours);
        vm.prank(arbiter);
        p2p.resolve(tradeId, bps, RULING);
        assertEq(p2p.claimable(buyer), uint256(tkln) * bps / 10_000);
        assertEq(p2p.claimable(buyer) + p2p.claimable(seller), tkln);
        assertEq(_held(), tkln);
    }
}

// ---------------------------------------------------------------- invariantes

/// @dev Crea, toma y termina ofertas y operaciones por todas las vías, con varias cuentas que hacen ambos papeles.
contract P2PHandler is Test {
    P2PEscrow p2p;
    address arbiter;
    address escalation;
    address[] actors;
    mapping(bytes32 action => uint256) public ok;
    /// @notice Una salida que debía funcionar revirtió.
    bool public stuck;

    constructor(P2PEscrow p2p_, address arbiter_, address escalation_, address[] memory actors_) {
        p2p = p2p_;
        arbiter = arbiter_;
        escalation = escalation_;
        actors = actors_;
    }

    function create(uint256 who, bool sell, uint128 amount, uint96 price) external {
        price = uint96(bound(price, 1e5, 1e7));
        amount = uint128(bound(amount, 1, 200 ether));
        vm.prank(actors[who % actors.length]);
        try p2p.createOffer(
            sell ? P2PEscrow.Side.Sell : P2PEscrow.Side.Buy,
            amount,
            price,
            1,
            200_000,
            1 hours,
            sell ? bytes32("c") : bytes32(0)
        ) {
            ++ok["create"];
        } catch {}
    }

    function take(uint256 who, uint256 seed, uint64 clp) external {
        uint256 n = p2p.offerCount();
        if (n == 0) return;
        uint256 id = seed % n + 1;
        P2PEscrow.Offer memory o = p2p.getOffer(id);
        uint256 max = uint256(o.remaining) * o.priceMilli / 1e21;
        if (max == 0) return;
        clp = uint64(bound(clp, 1, max > 200_000 ? 200_000 : max));
        vm.prank(actors[who % actors.length]);
        uint256 tkln = uint256(clp) * 1e21 / o.priceMilli;
        try p2p.takeOffer(id, clp, tkln, o.side == P2PEscrow.Side.Buy ? bytes32("c") : bytes32(0)) {
            ++ok["take"];
        } catch {}
    }

    function offerStatus(uint256 seed, uint8 how) external {
        uint256 n = p2p.offerCount();
        if (n == 0) return;
        uint256 id = seed % n + 1;
        P2PEscrow.Offer memory o = p2p.getOffer(id);
        if (o.status == P2PEscrow.OfferStatus.Closed) return;
        vm.prank(o.maker);
        if (how % 8 == 0) {
            p2p.closeOffer(id);
            ++ok["close"];
        } else {
            p2p.setOfferPaused(id, how % 4 == 1);
        }
    }

    function pay(uint256 seed) external {
        (uint256 id, P2PEscrow.Trade memory t) = _pick(seed, P2PEscrow.TradeStatus.AwaitingPayment);
        if (id == 0) return;
        vm.prank(t.buyer);
        p2p.markPaid(id, "r");
        ++ok["pay"];
    }

    function dispute(uint256 seed, bool byBuyer) external {
        (uint256 id, P2PEscrow.Trade memory t) = _pick(seed, P2PEscrow.TradeStatus.Paid);
        if (id == 0) return;
        vm.prank(byBuyer ? t.buyer : t.seller);
        p2p.openDispute(id);
        ++ok["dispute"];
    }

    function resolve(uint256 seed, uint256 bps, bool escalated) external {
        (uint256 id, P2PEscrow.Trade memory t) = _pick(seed, P2PEscrow.TradeStatus.Disputed);
        if (id == 0) return;
        uint256 from = escalated ? t.deadline : t.deadline - 12 days;
        if (block.timestamp < from) vm.warp(from);
        vm.prank(escalated ? escalation : arbiter);
        p2p.resolve(id, bound(bps, 0, 10_000), "x");
        ++ok["resolve"];
    }

    /// @dev Vendedor o comprador terminan desde cualquier estado abierto: no debe fallar nunca.
    function end(uint256 seed, uint8 status, bool bySeller) external {
        (uint256 id, P2PEscrow.Trade memory t) = _pick(seed, P2PEscrow.TradeStatus(status % 3));
        if (id == 0) return;
        vm.prank(bySeller ? t.seller : t.buyer);
        if (bySeller) {
            try p2p.release(id) {
                ++ok["release"];
            } catch {
                stuck = true;
            }
        } else {
            try p2p.cancelTrade(id) {
                ++ok["cancel"];
            } catch {
                stuck = true;
            }
        }
    }

    function expire(uint256 seed) external {
        (uint256 id, P2PEscrow.Trade memory t) = _pick(seed, P2PEscrow.TradeStatus.AwaitingPayment);
        if (id == 0) return;
        if (block.timestamp < t.deadline + 30 minutes) vm.warp(t.deadline + 30 minutes);
        try p2p.cancelExpired(id) {
            ++ok["expire"];
        } catch {
            stuck = true;
        }
    }

    function withdraw(uint256 who) external {
        address a = actors[who % actors.length];
        if (p2p.claimable(a) == 0) return;
        try p2p.withdraw(a) {
            ++ok["withdraw"];
        } catch {
            stuck = true;
        }
    }

    function _pick(uint256 seed, P2PEscrow.TradeStatus status)
        internal
        view
        returns (uint256, P2PEscrow.Trade memory t)
    {
        uint256 n = p2p.tradeCount();
        for (uint256 i; i < n; ++i) {
            uint256 id = (seed % n + i) % n + 1;
            t = p2p.getTrade(id);
            if (t.status == status) return (id, t);
        }
        return (0, t);
    }
}

contract P2PInvariantTest is StdInvariant, P2PBase {
    P2PHandler handler;
    address[] actors;

    function setUp() public override {
        super.setUp();
        actors = [seller, buyer, stranger];
        _fund(buyer, 1_000 ether);
        _fund(stranger, 1_000 ether);
        handler = new P2PHandler(p2p, arbiter, escalation, actors);
        targetContract(address(handler));
    }

    /// @dev saldo = restante de ofertas de venta + operaciones abiertas + por retirar. Además, nadie más cobra.
    function invariant_BalanceMatchesWhatIsOwed() public view {
        uint256 owed;
        uint256 outside;
        for (uint256 i; i < actors.length; ++i) {
            owed += p2p.claimable(actors[i]);
            outside += token.balanceOf(actors[i], TKLN);
        }
        for (uint256 id = 1; id <= p2p.offerCount(); ++id) {
            P2PEscrow.Offer memory o = p2p.getOffer(id);
            if (o.side == P2PEscrow.Side.Sell) owed += o.remaining;
            if (o.status == P2PEscrow.OfferStatus.Closed) assertEq(o.remaining, 0);
        }
        for (uint256 id = 1; id <= p2p.tradeCount(); ++id) {
            P2PEscrow.Trade memory t = p2p.getTrade(id);
            if (t.status <= P2PEscrow.TradeStatus.Disputed) owed += t.tkln;
        }
        assertEq(_held(), owed);
        assertEq(_held() + outside, 3_000 ether);
    }

    function invariant_OpenCountersMatch() public view {
        for (uint256 i; i < actors.length; ++i) {
            uint256 n;
            for (uint256 id = 1; id <= p2p.tradeCount(); ++id) {
                P2PEscrow.Trade memory t = p2p.getTrade(id);
                if (t.buyer == actors[i] && t.status <= P2PEscrow.TradeStatus.Disputed) ++n;
            }
            assertEq(p2p.openTrades(actors[i]), n);
            assertLe(n, p2p.maxOpenTrades());
        }
    }

    function invariant_ExitsNeverFail() public view {
        assertFalse(handler.stuck());
    }

    /// @dev Si el handler no llegara a estos estados, los invariantes pasarían en vacío.
    function test_HandlerReachesEveryPath() public {
        handler.create(0, true, 100 ether, 1e6);
        handler.create(1, false, 100 ether, 1e6);
        for (uint256 i; i < 3; ++i) {
            handler.take(2, 0, 1_000);
            handler.pay(0);
        }
        handler.take(0, 1, 1_000); // sobre la oferta de compra
        handler.expire(0);
        handler.dispute(0, true);
        handler.resolve(0, 5_000, false);
        handler.dispute(0, false);
        handler.resolve(0, 5_000, true);
        handler.end(0, 1, true);
        handler.take(2, 0, 1_000);
        handler.end(0, 0, false);
        handler.offerStatus(0, 0);
        handler.withdraw(0);
        string[10] memory actions = [
            "create", "take", "pay", "expire", "dispute", "resolve", "release", "cancel", "close", "withdraw"
        ];
        for (uint256 i; i < actions.length; ++i) {
            assertGt(handler.ok(bytes32(bytes(actions[i]))), 0, actions[i]);
        }
        invariant_BalanceMatchesWhatIsOwed();
        invariant_OpenCountersMatch();
        invariant_ExitsNeverFail();
    }
}
