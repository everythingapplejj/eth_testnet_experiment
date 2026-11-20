// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AssignmentTestBase} from "./helpers/AssignmentTestBase.sol";
import {TokenEscrow} from "../TokenEscrow.sol";

contract TokenEscrowTest is AssignmentTestBase {
    TokenEscrow e;

    function setUp() public override {
        super.setUp();
        e = new TokenEscrow(address(t));
        allow(address(e), 100 ether);
        vm.prank(A);
        e.createEscrow(B, 20 ether, 100100);
    }

    function testFunded() public {
        assertEq(t.balanceOf(address(e)), 20 ether);
        assertEq(uint256(e.getEscrowStatus(0)), 0);
    }

    function testRelease() public {
        vm.prank(A);
        e.confirmDelivery(0);
        assertEq(t.balanceOf(B), 1020 ether);
        assertEq(uint256(e.getEscrowStatus(0)), 1);
    }

    function testDoubleRelease() public {
        vm.prank(A);
        e.confirmDelivery(0);
        vm.expectRevert();
        vm.prank(A);
        e.confirmDelivery(0);
    }

    function testUnauthorizedRelease() public {
        vm.expectRevert();
        vm.prank(B);
        e.confirmDelivery(0);
        vm.expectRevert();
        vm.prank(C);
        e.confirmDelivery(0);
    }

    function testEarlyRefund() public {
        vm.warp(100099);
        vm.expectRevert();
        vm.prank(A);
        e.requestRefund(0);
    }

    function testDeadlineRefund() public {
        vm.warp(100100);
        vm.expectRevert();
        vm.prank(A);
        e.confirmDelivery(0);
        vm.prank(A);
        e.requestRefund(0);
        assertEq(t.balanceOf(A), 1000 ether);
        assertEq(uint256(e.getEscrowStatus(0)), 2);
    }

    function testReleaseThenRefund() public {
        vm.prank(A);
        e.confirmDelivery(0);
        vm.warp(100100);
        vm.expectRevert();
        vm.prank(A);
        e.requestRefund(0);
    }

    function testRefundThenReleaseAndRefund() public {
        vm.warp(100100);
        vm.prank(A);
        e.requestRefund(0);
        vm.expectRevert();
        vm.prank(A);
        e.confirmDelivery(0);
        vm.expectRevert();
        vm.prank(A);
        e.requestRefund(0);
    }

    function testUnauthorizedRefund() public {
        vm.warp(100100);
        vm.expectRevert();
        vm.prank(B);
        e.requestRefund(0);
        vm.expectRevert();
        vm.prank(C);
        e.requestRefund(0);
    }

    function testInvalidCreation() public {
        vm.expectRevert();
        vm.prank(A);
        e.createEscrow(address(0), 1, 100101);
        vm.expectRevert();
        vm.prank(A);
        e.createEscrow(B, 0, 100101);
        vm.expectRevert();
        vm.prank(A);
        e.createEscrow(B, 1, 100000);
    }
    event Settled(uint256 indexed id, TokenEscrow.Status status);

    function testSettlementEvent() public {
        vm.expectEmit(true, false, false, true, address(e));
        emit Settled(0, TokenEscrow.Status.Released);
        vm.prank(A);
        e.confirmDelivery(0);
    }

    function test_InvalidTokenAddress() public {
        vm.expectRevert("TokenEscrow: zero token address");
        new TokenEscrow(address(0));
        vm.expectRevert("TokenEscrow: token is not a contract");
        new TokenEscrow(A);
    }

    function test_FailedFundingDoesNotConsumeIdOrCustody() public {
        allow(address(e), 0);
        vm.expectRevert("IlliniToken: insufficient allowance");
        vm.prank(A);
        e.createEscrow(B, 10 ether, 100200);
        assertEq(t.balanceOf(address(e)), 20 ether);
        allow(address(e), 10 ether);
        vm.prank(A);
        uint256 id = e.createEscrow(B, 10 ether, 100200);
        assertEq(id, 1);
        assertEq(t.balanceOf(address(e)), 30 ether);
    }

    function test_IndependentEscrowsAndMissingIds() public {
        vm.prank(A);
        uint256 id = e.createEscrow(C, 10 ether, 100200);
        vm.prank(A);
        e.confirmDelivery(0);
        assertEq(uint256(e.getEscrowStatus(id)), uint256(TokenEscrow.Status.Funded));
        vm.warp(100200);
        vm.prank(A);
        e.requestRefund(id);
        assertEq(t.balanceOf(address(e)), 0);
        vm.expectRevert("TokenEscrow: invalid escrow ID");
        e.getEscrowStatus(100);
    }
}
