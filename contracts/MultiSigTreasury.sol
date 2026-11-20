// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract MultiSigTreasury is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable illiniToken;
    mapping(address => bool) public isOwner;
    mapping(uint256 => mapping(address => bool)) public approved;

    struct Proposal {
        address to;
        uint256 amount;
        uint256 approvals;
        bool executed;
    }
    Proposal[] public proposals;
    event Proposed(uint256 indexed id, address indexed to, uint256 amount);
    event Approved(uint256 indexed id, address indexed owner);
    event Executed(uint256 indexed id);
    modifier onlyOwner() {
        require(isOwner[msg.sender], "MultiSigTreasury: only owner");
        _;
    }

    constructor(address tokenAddress, address[3] memory owners) {
        require(tokenAddress != address(0), "MultiSigTreasury: zero token address");
        require(tokenAddress.code.length > 0, "MultiSigTreasury: token is not a contract");
        illiniToken = IERC20(tokenAddress);
        for (uint256 i; i < 3; i++) {
            require(
                owners[i] != address(0) && !isOwner[owners[i]], "MultiSigTreasury: invalid owners"
            );
            isOwner[owners[i]] = true;
        }
    }

    /// @notice Proposing does not automatically approve.
    function proposeTransfer(address to, uint256 amount) external onlyOwner returns (uint256 id) {
        require(to != address(0) && amount > 0, "MultiSigTreasury: invalid transfer");
        id = proposals.length;
        proposals.push(Proposal(to, amount, 0, false));
        emit Proposed(id, to, amount);
    }

    function approveTransfer(uint256 id) external onlyOwner {
        require(id < proposals.length, "MultiSigTreasury: invalid proposal ID");
        Proposal storage p = proposals[id];
        require(!p.executed && !approved[id][msg.sender], "MultiSigTreasury: invalid approval");
        approved[id][msg.sender] = true;
        p.approvals++;
        emit Approved(id, msg.sender);
    }

    function executeTransfer(uint256 id) external onlyOwner nonReentrant {
        require(id < proposals.length, "MultiSigTreasury: invalid proposal ID");
        Proposal storage p = proposals[id];
        require(!p.executed && p.approvals >= 2, "MultiSigTreasury: not executable");
        p.executed = true;
        illiniToken.safeTransfer(p.to, p.amount);
        emit Executed(id);
    }

    function getApprovalCount(uint256 id) external view returns (uint256) {
        require(id < proposals.length, "MultiSigTreasury: invalid proposal ID");
        return proposals[id].approvals;
    }
}
