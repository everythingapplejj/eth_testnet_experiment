pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IlliniToken} from "../IlliniToken.sol";

contract IlliniTokenTest is Test {
    IlliniToken token;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    function setUp() public {
        token = new IlliniToken();
    }

    function test_InitialSupplyAndMetadata() public view {
        assertEq(token.name(), "IlliniToken");
        assertEq(token.symbol(), "ILT");
        assertEq(token.decimals(), 18);
        assertEq(token.totalSupply(), 1_000_000 ether);
        assertEq(token.balanceOf(address(this)), token.totalSupply());
        assertEq(token.owner(), address(this));
    }

    function test_OwnerCanMint() public {
        token.mint(alice, 100 ether);
        assertEq(token.balanceOf(alice), 100 ether);
        assertEq(token.totalSupply(), 1_000_100 ether);
    }

    function test_RevertWhenNonOwnerMints() public {
        vm.expectRevert("IlliniToken: caller is not the owner");
        vm.prank(alice);
        token.mint(alice, 100 ether);
    }

    function test_BurnReducesSupplyAndOwnBalance() public {
        token.transfer(alice, 100 ether);
        vm.prank(alice);
        token.burn(40 ether);
        assertEq(token.balanceOf(alice), 60 ether);
        assertEq(token.totalSupply(), 999_960 ether);
    }

    function test_RevertWhenBurnExceedsBalance() public {
        vm.expectRevert("IlliniToken: burn exceeds balance");
        vm.prank(alice);
        token.burn(1);
    }

    function test_SelfTransferPreservesBalanceAndSupply() public {
        token.transfer(alice, 100 ether);
        vm.prank(alice);
        token.transfer(alice, 100 ether);
        assertEq(token.balanceOf(alice), 100 ether);
        assertEq(token.totalSupply(), 1_000_000 ether);
    }

    function test_TransferFromConsumesFiniteAllowance() public {
        token.approve(alice, 100 ether);
        vm.prank(alice);
        token.transferFrom(address(this), bob, 40 ether);
        assertEq(token.balanceOf(bob), 40 ether);
        assertEq(token.allowance(address(this), alice), 60 ether);
    }

    function test_UnlimitedAllowanceRemainsUnlimited() public {
        token.approve(alice, type(uint256).max);
        vm.prank(alice);
        token.transferFrom(address(this), bob, 40 ether);
        assertEq(token.allowance(address(this), alice), type(uint256).max);
    }

    function test_FailedTransferDoesNotConsumeAllowance() public {
        vm.prank(alice);
        token.approve(bob, 100 ether);
        vm.expectRevert("IlliniToken: insufficient balance");
        vm.prank(bob);
        token.transferFrom(alice, bob, 100 ether);
        assertEq(token.allowance(alice, bob), 100 ether);
    }
}
