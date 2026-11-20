// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AssignmentTestBase} from "./helpers/AssignmentTestBase.sol";
import {TokenMarketplace} from "../TokenMarketplace.sol";

contract TokenMarketplaceTest is AssignmentTestBase {
    TokenMarketplace m;

    function setUp() public override {
        super.setUp();
        m = new TokenMarketplace(address(t));
        m.addProduct("Book", 10 ether, 2);
        allow(address(m), 100 ether);
    }

    function testProduct() public {
        TokenMarketplace.Product memory p = m.getProduct(0);
        require(keccak256(bytes(p.name)) == keccak256("Book"));
        assertEq(p.price, 10 ether);
        assertEq(p.stock, 2);
    }

    function testOwnerOnly() public {
        vm.expectRevert();
        vm.prank(A);
        m.addProduct("X", 1, 1);
        vm.expectRevert();
        vm.prank(A);
        m.updateProductPrice(0, 1);
    }

    function testPurchase() public {
        uint256 beforeBalance = t.balanceOf(address(this));
        vm.prank(A);
        m.buyProduct(0);
        assertEq(m.getProduct(0).stock, 1);
        assertEq(t.balanceOf(address(this)), beforeBalance + 10 ether);
    }

    function testMissingProduct() public {
        vm.expectRevert();
        vm.prank(A);
        m.buyProduct(1);
    }

    function testOutOfStock() public {
        vm.prank(A);
        m.buyProduct(0);
        vm.prank(A);
        m.buyProduct(0);
        vm.expectRevert();
        vm.prank(A);
        m.buyProduct(0);
    }

    function testPaymentRollback() public {
        allow(address(m), 0);
        vm.expectRevert();
        vm.prank(A);
        m.buyProduct(0);
        assertEq(m.getProduct(0).stock, 2);
    }

    function testPriceUpdate() public {
        m.updateProductPrice(0, 20 ether);
        vm.prank(A);
        m.buyProduct(0);
        assertEq(t.balanceOf(A), 980 ether);
    }

    function testInsufficientBalance() public {
        m.updateProductPrice(0, 1001 ether);
        allow(address(m), type(uint256).max);
        vm.expectRevert();
        vm.prank(A);
        m.buyProduct(0);
        assertEq(m.getProduct(0).stock, 2);
    }
    event Purchased(address indexed buyer, uint256 indexed id, uint256 price);

    function testPurchaseEvent() public {
        vm.expectEmit(true, true, false, true, address(m));
        emit Purchased(A, 0, 10 ether);
        vm.prank(A);
        m.buyProduct(0);
    }

    function test_InvalidTokenAddress() public {
        vm.expectRevert("TokenMarketplace: zero token address");
        new TokenMarketplace(address(0));
        vm.expectRevert("TokenMarketplace: token is not a contract");
        new TokenMarketplace(A);
    }

    function test_UnknownPriceUpdateAndInvalidProductInputs() public {
        vm.expectRevert("TokenMarketplace: invalid product ID");
        m.updateProductPrice(99, 1);
        vm.expectRevert("TokenMarketplace: invalid product");
        m.addProduct("", 1, 1);
        vm.expectRevert("TokenMarketplace: invalid product");
        m.addProduct("Book", 0, 1);
        vm.expectRevert("TokenMarketplace: zero price");
        m.updateProductPrice(0, 0);
    }
}
