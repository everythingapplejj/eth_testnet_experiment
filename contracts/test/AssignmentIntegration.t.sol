// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AssignmentTestBase} from "./helpers/AssignmentTestBase.sol";
import {TokenFaucet} from "../TokenFaucet.sol";
import {TokenVault} from "../TokenVault.sol";
import {TokenTimelock} from "../TokenTimelock.sol";
import {TokenSpender} from "../TokenSpender.sol";
import {TokenMarketplace} from "../TokenMarketplace.sol";
import {TokenEscrow} from "../TokenEscrow.sol";
import {MultiSigTreasury} from "../MultiSigTreasury.sol";
import {ApprovalSecurityLab} from "../ApprovalSecurityLab.sol";

/// @notice Integration coverage uses the existing token, faucet, lending vault and timelock unchanged.
contract AssignmentIntegrationTest is AssignmentTestBase {
    TokenFaucet faucet;
    TokenVault vault;
    TokenTimelock timelock;
    TokenSpender spender;
    TokenMarketplace market;
    TokenEscrow escrow;
    MultiSigTreasury treasury;
    ApprovalSecurityLab lab;

    function setUp() public override {
        super.setUp();
        faucet = new TokenFaucet(address(t));
        vault = new TokenVault(address(t), 2000 ether);
        timelock = new TokenTimelock(address(t));
        spender = new TokenSpender(address(t), B);
        market = new TokenMarketplace(address(t));
        escrow = new TokenEscrow(address(t));
        treasury = new MultiSigTreasury(address(t), [A, B, C]);
        lab = new ApprovalSecurityLab(address(t));
    }

    function test_FaucetTokensCanFundMarketplacePurchase() public {
        t.approve(address(faucet), 100 ether);
        faucet.depositTokens(100 ether);
        uint256 id = market.addProduct("Lab notebook", 40 ether, 2);
        vm.startPrank(D);
        faucet.requestTokens();
        t.approve(address(market), 40 ether);
        market.buyProduct(id);
        vm.stopPrank();
        assertEq(t.balanceOf(D), 60 ether);
        assertEq(market.getProduct(id).stock, 1);
        assertEq(t.allowance(D, address(market)), 0);
        assertEq(t.totalSupply(), 1_000_000 ether);
    }

    function test_VaultWithdrawalCanFundEscrowAndSellerTimelock() public {
        vm.startPrank(A);
        t.approve(address(vault), 100 ether);
        vault.deposit(100 ether);
        vault.withdraw(40 ether);
        t.approve(address(escrow), 40 ether);
        uint256 id = escrow.createEscrow(B, 40 ether, block.timestamp + 1 days);
        escrow.confirmDelivery(id);
        vm.stopPrank();
        vm.startPrank(B);
        t.approve(address(timelock), 40 ether);
        uint256 lockId = timelock.createLock(D, 40 ether, block.timestamp + 1 days);
        vm.stopPrank();
        vm.warp(block.timestamp + 1 days);
        vm.prank(D);
        timelock.withdraw(lockId);
        assertEq(t.balanceOf(D), 40 ether);
        assertEq(t.balanceOf(address(escrow)), 0);
        assertEq(t.balanceOf(address(timelock)), 0);
        assertEq(vault.depositBalance(A), 60 ether);
        assertEq(t.totalSupply(), 1_000_000 ether);
    }

    function test_TreasuryPaymentCanBeUsedWithExistingVault() public {
        t.transfer(address(treasury), 50 ether);
        vm.prank(A);
        uint256 id = treasury.proposeTransfer(D, 50 ether);
        vm.prank(A);
        treasury.approveTransfer(id);
        vm.prank(B);
        treasury.approveTransfer(id);
        vm.prank(C);
        treasury.executeTransfer(id);
        vm.startPrank(D);
        t.approve(address(vault), 50 ether);
        vault.deposit(50 ether);
        vault.redeem(vault.shares(D));
        vm.stopPrank();
        assertEq(t.balanceOf(D), 50 ether);
        assertEq(vault.totalShares(), 0);
        assertEq(t.balanceOf(address(treasury)), 0);
    }

    function test_DelegatedPaymentDoesNotAffectVaultDebtOrOtherAllowances() public {
        vm.startPrank(A);
        t.approve(address(vault), 500 ether);
        vault.deposit(500 ether);
        vm.stopPrank();
        vm.deal(B, 1 ether);
        vm.startPrank(B);
        vault.addCollateral{value: 1 ether}();
        vault.borrow(100 ether);
        vm.stopPrank();
        allow(address(spender), 20 ether);
        allow(address(lab), 7 ether);
        vm.prank(A);
        spender.spendTokens(A, 20 ether);
        assertEq(t.allowance(A, address(spender)), 0);
        assertEq(t.allowance(A, address(lab)), 7 ether);
        assertEq(vault.debtOf(B), 100 ether);
        vm.startPrank(B);
        t.approve(address(vault), 100 ether);
        vault.repay(100 ether);
        vault.removeCollateral(1 ether);
        vm.stopPrank();
        uint256 aliceShares = vault.shares(A);
        vm.prank(A);
        vault.redeem(aliceShares);
        assertEq(vault.debtOf(B), 0);
        assertEq(t.balanceOf(A), 980 ether);
        assertEq(t.balanceOf(B), 1020 ether);
    }

    function test_LabCannotSpendUnapprovedEscrowOrVaultCustody() public {
        vm.startPrank(A);
        t.approve(address(vault), 100 ether);
        vault.deposit(100 ether);
        t.approve(address(escrow), 50 ether);
        escrow.createEscrow(B, 50 ether, block.timestamp + 1 days);
        vm.stopPrank();
        allow(address(lab), type(uint256).max);
        vm.prank(C);
        lab.executeApprovedTransfer(A, D, 850 ether);
        vm.expectRevert("IlliniToken: insufficient allowance");
        lab.executeApprovedTransfer(address(vault), D, 1);
        vm.expectRevert("IlliniToken: insufficient allowance");
        lab.executeApprovedTransfer(address(escrow), D, 1);
        assertEq(t.balanceOf(address(vault)), 100 ether);
        assertEq(t.balanceOf(address(escrow)), 50 ether);
        assertEq(vault.depositBalance(A), 100 ether);
        allow(address(lab), 0);
        vm.prank(A);
        vault.withdraw(100 ether);
        vm.expectRevert("IlliniToken: insufficient allowance");
        lab.executeApprovedTransfer(A, D, 1);
        assertEq(t.balanceOf(A), 100 ether);
    }
}
