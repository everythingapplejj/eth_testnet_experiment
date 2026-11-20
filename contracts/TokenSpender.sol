// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @notice Only the payer can initiate a payment; the payee is fixed at deployment.
contract TokenSpender is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable illiniToken;
    address public immutable payee;
    mapping(address => uint256) public totalPaid;
    event Payment(address indexed payer, address indexed payee, uint256 amount);

    constructor(address tokenAddress, address recipient) {
        require(tokenAddress != address(0), "TokenSpender: zero token address");
        require(tokenAddress.code.length > 0, "TokenSpender: token is not a contract");
        illiniToken = IERC20(tokenAddress);
        require(recipient != address(0), "TokenSpender: zero payee");
        payee = recipient;
    }

    function spendTokens(address from, uint256 amount) external nonReentrant {
        require(msg.sender == from, "TokenSpender: only payer");
        require(amount > 0, "TokenSpender: zero amount");
        totalPaid[from] += amount;
        illiniToken.safeTransferFrom(from, payee, amount);
        emit Payment(from, payee, amount);
    }

    function checkAllowance(address user) external view returns (uint256) {
        return illiniToken.allowance(user, address(this));
    }

    function checkBalance(address user) external view returns (uint256) {
        return illiniToken.balanceOf(user);
    }
}
