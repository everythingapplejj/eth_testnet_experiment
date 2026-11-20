// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IlliniToken} from "../../IlliniToken.sol";

/// @dev Every new module is tested against the existing main-branch token.
abstract contract AssignmentTestBase is Test {
    IlliniToken internal t;
    address internal A = makeAddr("alice");
    address internal B = makeAddr("bob");
    address internal C = makeAddr("charlie");
    address internal D = makeAddr("dana");

    function setUp() public virtual {
        vm.warp(100000);
        t = new IlliniToken();
        t.transfer(A, 1000 ether);
        t.transfer(B, 1000 ether);
    }

    function allow(address spender, uint256 amount) internal {
        vm.prank(A);
        t.approve(spender, amount);
    }
}
