pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IlliniToken} from "../IlliniToken.sol";
import {TokenFaucet} from "../TokenFaucet.sol";

contract TokenFaucetTest is Test {
    IlliniToken token;
    TokenFaucet faucet;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    function setUp() public {
        vm.warp(0);
        token = new IlliniToken();
        faucet = new TokenFaucet(address(token));
        token.approve(address(faucet), type(uint256).max);
        faucet.depositTokens(1_000 ether);
    }

    function test_FirstRequestAtTimestampZeroSucceeds() public {
        vm.prank(alice);
        faucet.requestTokens();
        assertEq(token.balanceOf(alice), 100 ether);
        assertEq(faucet.getRemainingTime(alice), 24 hours);
    }

    function test_RevertDuringCooldownEvenAtTimestampZero() public {
        vm.prank(alice);
        faucet.requestTokens();
        vm.expectRevert("TokenFaucet: cooldown active");
        vm.prank(alice);
        faucet.requestTokens();
    }

    function test_RequestSucceedsExactlyAfterCooldown() public {
        vm.prank(alice);
        faucet.requestTokens();
        vm.warp(24 hours - 1);
        assertEq(faucet.getRemainingTime(alice), 1);
        vm.warp(24 hours);
        vm.prank(alice);
        faucet.requestTokens();
        assertEq(token.balanceOf(alice), 200 ether);
        assertEq(faucet.lastRequestTime(alice), 24 hours);
    }

    function test_WalletCooldownsAreIndependent() public {
        vm.prank(alice);
        faucet.requestTokens();
        assertEq(faucet.getRemainingTime(bob), 0);
        vm.prank(bob);
        faucet.requestTokens();
        assertEq(token.balanceOf(bob), 100 ether);
    }

    function test_DepositUpdatesFaucetBalance() public {
        faucet.depositTokens(250 ether);
        assertEq(faucet.getFaucetBalance(), 1_250 ether);
    }

    function test_UnfundedRequestDoesNotStartCooldown() public {
        TokenFaucet empty = new TokenFaucet(address(token));
        vm.warp(5);
        vm.expectRevert("TokenFaucet: insufficient balance");
        vm.prank(alice);
        empty.requestTokens();
        assertEq(empty.lastRequestTime(alice), 0);
        assertEq(empty.getRemainingTime(alice), 0);
        token.transfer(address(empty), 100 ether);
        vm.prank(alice);
        empty.requestTokens();
        assertEq(empty.lastRequestTime(alice), 5);
    }

    function test_RevertWhenDepositingWithoutApproval() public {
        token.transfer(alice, 100 ether);
        vm.expectRevert("IlliniToken: insufficient allowance");
        vm.prank(alice);
        faucet.depositTokens(100 ether);
        assertEq(faucet.getFaucetBalance(), 1_000 ether);
    }
}
