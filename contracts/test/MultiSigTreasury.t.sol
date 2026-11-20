// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AssignmentTestBase} from "./helpers/AssignmentTestBase.sol";
import {MultiSigTreasury} from "../MultiSigTreasury.sol";

contract MultiSigTreasuryTest is AssignmentTestBase {
    MultiSigTreasury q;

    function setUp() public override {
        super.setUp();
        q = new MultiSigTreasury(address(t), [A, B, C]);
        t.transfer(address(q), 100 ether);
        vm.prank(A);
        q.proposeTransfer(D, 20 ether);
    }

    function approveTwo() internal {
        vm.prank(A);
        q.approveTransfer(0);
        vm.prank(B);
        q.approveTransfer(0);
    }

    function testOwners() public {
        require(q.isOwner(A) && q.isOwner(B) && q.isOwner(C) && !q.isOwner(D));
    }

    function testInvalidOwners() public {
        vm.expectRevert();
        new MultiSigTreasury(address(t), [A, A, C]);
        vm.expectRevert();
        new MultiSigTreasury(address(t), [A, B, address(0)]);
    }

    function testProposalNoAutoApproval() public {
        assertEq(q.getApprovalCount(0), 0);
        (address to, uint256 amount,, bool executed) = q.proposals(0);
        require(to == D && !executed);
        assertEq(amount, 20 ether);
    }

    function testOutsider() public {
        vm.expectRevert();
        vm.prank(D);
        q.proposeTransfer(A, 1);
        vm.expectRevert();
        vm.prank(D);
        q.approveTransfer(0);
        vm.expectRevert();
        vm.prank(D);
        q.executeTransfer(0);
    }

    function testDuplicateApproval() public {
        vm.prank(A);
        q.approveTransfer(0);
        vm.expectRevert();
        vm.prank(A);
        q.approveTransfer(0);
        assertEq(q.getApprovalCount(0), 1);
    }

    function testOneApproval() public {
        vm.prank(A);
        q.approveTransfer(0);
        vm.expectRevert();
        vm.prank(A);
        q.executeTransfer(0);
    }

    function testTwoApprovals() public {
        approveTwo();
        vm.prank(C);
        q.executeTransfer(0);
        assertEq(t.balanceOf(D), 20 ether);
    }

    function testReplay() public {
        approveTwo();
        vm.prank(A);
        q.executeTransfer(0);
        vm.expectRevert();
        vm.prank(B);
        q.executeTransfer(0);
    }

    function testInsufficientFundsRollback() public {
        vm.prank(A);
        q.proposeTransfer(D, 101 ether);
        vm.prank(A);
        q.approveTransfer(1);
        vm.prank(B);
        q.approveTransfer(1);
        vm.expectRevert();
        vm.prank(A);
        q.executeTransfer(1);
        (,,, bool executed) = q.proposals(1);
        require(!executed);
    }

    function testMissingProposal() public {
        vm.expectRevert();
        vm.prank(A);
        q.approveTransfer(100);
    }
    event Proposed(uint256 indexed id, address indexed to, uint256 amount);
    event Approved(uint256 indexed id, address indexed owner);
    event Executed(uint256 indexed id);

    function testGovernanceEvents() public {
        vm.expectEmit(true, true, false, true, address(q));
        emit Proposed(1, D, 5 ether);
        vm.prank(A);
        q.proposeTransfer(D, 5 ether);
        vm.expectEmit(true, true, false, true, address(q));
        emit Approved(1, A);
        vm.prank(A);
        q.approveTransfer(1);
        vm.prank(B);
        q.approveTransfer(1);
        vm.expectEmit(true, false, false, true, address(q));
        emit Executed(1);
        vm.prank(A);
        q.executeTransfer(1);
    }

    function test_InvalidTokenAddress() public {
        vm.expectRevert("MultiSigTreasury: zero token address");
        new MultiSigTreasury(address(0), [A, B, C]);
        vm.expectRevert("MultiSigTreasury: token is not a contract");
        new MultiSigTreasury(D, [A, B, C]);
    }

    function test_FailedExecutionCanRetryAfterFunding() public {
        vm.prank(A);
        uint256 id = q.proposeTransfer(D, 101 ether);
        vm.prank(A);
        q.approveTransfer(id);
        vm.prank(B);
        q.approveTransfer(id);
        vm.expectRevert("IlliniToken: insufficient balance");
        vm.prank(C);
        q.executeTransfer(id);
        t.transfer(address(q), 1 ether);
        vm.prank(C);
        q.executeTransfer(id);
        assertEq(t.balanceOf(D), 101 ether);
    }
}
