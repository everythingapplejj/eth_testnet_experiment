// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {TestToken} from "../TestToken.sol";

/// Runs on Foundry's in-memory EVM: no RPC, no gas costs, no Sepolia ETH.
contract TestTokenTest is Test {
    TestToken token;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address charlie = makeAddr("charlie");
    address dana = makeAddr("dana");

    function setUp() public {
        vm.prank(alice); // next call comes from alice → she is the deployer
        token = new TestToken(1_000 ether);
    }

    function test_DeployerGetsSupply() public view {
        assertEq(token.balanceOf(alice), 1_000 ether);
        assertEq(token.totalSupply(), 1_000 ether);
    }

    function test_Transfer() public {
        vm.prank(alice);
        token.transfer(bob, 100 ether);
        assertEq(token.balanceOf(bob), 100 ether);
    }

    function test_ApproveThenTransferFrom() public {
        vm.prank(alice);
        token.transfer(bob, 100 ether);

        vm.prank(bob);
        token.approve(charlie, 40 ether); // bob lets charlie spend 40

        vm.prank(charlie);
        token.transferFrom(bob, dana, 40 ether); // charlie moves bob's tokens — bob doesn't sign

        assertEq(token.balanceOf(dana), 40 ether);
        assertEq(token.allowance(bob, charlie), 0);
    }

    function test_RevertWhen_SpendingBeyondAllowance() public {
        vm.prank(alice);
        token.approve(charlie, 10 ether);

        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientAllowance.selector, charlie, 10 ether, 11 ether
            )
        );
        vm.prank(charlie);
        token.transferFrom(alice, dana, 11 ether);
    }
}
