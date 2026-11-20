// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AssignmentTestBase} from "./helpers/AssignmentTestBase.sol";
import {TokenSpender} from "../TokenSpender.sol";

contract TokenSpenderTest is AssignmentTestBase {
    TokenSpender s;

    function setUp() public override {
        super.setUp();
        s = new TokenSpender(address(t), C);
    }

    function testPayment() public {
        allow(address(s), 50 ether);
        vm.prank(A);
        s.spendTokens(A, 20 ether);
        assertEq(s.checkAllowance(A), 30 ether);
        assertEq(s.checkBalance(A), 980 ether);
        assertEq(s.totalPaid(A), 20 ether);
        assertEq(t.balanceOf(C), 20 ether);
    }

    function testNoApproval() public {
        vm.expectRevert();
        vm.prank(A);
        s.spendTokens(A, 1);
    }

    function testAboveAllowance() public {
        allow(address(s), 10);
        vm.expectRevert();
        vm.prank(A);
        s.spendTokens(A, 11);
    }

    function testAboveBalance() public {
        allow(address(s), type(uint256).max);
        vm.expectRevert();
        vm.prank(A);
        s.spendTokens(A, 1001 ether);
        assertEq(s.totalPaid(A), 0);
    }

    function testUnauthorized() public {
        allow(address(s), 100);
        vm.expectRevert();
        vm.prank(B);
        s.spendTokens(A, 10);
    }

    function testRevoked() public {
        allow(address(s), 100);
        allow(address(s), 0);
        vm.expectRevert();
        vm.prank(A);
        s.spendTokens(A, 1);
    }

    function testZeroPayee() public {
        vm.expectRevert();
        new TokenSpender(address(t), address(0));
    }
    event Payment(address indexed payer, address indexed payee, uint256 amount);

    function testPaymentEvent() public {
        allow(address(s), 10 ether);
        vm.expectEmit(true, true, false, true, address(s));
        emit Payment(A, C, 10 ether);
        vm.prank(A);
        s.spendTokens(A, 10 ether);
    }

    function test_InvalidTokenAddress() public {
        vm.expectRevert("TokenSpender: zero token address");
        new TokenSpender(address(0), B);
        vm.expectRevert("TokenSpender: token is not a contract");
        new TokenSpender(A, B);
    }

    function test_ExistingTokenAndFailedPaymentAccounting() public {
        assertEq(address(s.illiniToken()), address(t));
        allow(address(s), 5 ether);
        vm.expectRevert("IlliniToken: insufficient allowance");
        vm.prank(A);
        s.spendTokens(A, 6 ether);
        assertEq(s.totalPaid(A), 0);
        assertEq(t.allowance(A, address(s)), 5 ether);
        assertEq(t.balanceOf(C), 0);
    }
}
