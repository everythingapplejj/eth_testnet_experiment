// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract TokenFaucet is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant CLAIM_AMOUNT = 100 ether;
    uint256 public constant COOLDOWN = 24 hours;
    IERC20 public immutable illiniToken;
    mapping(address => uint256) public lastRequestTime;
    mapping(address => bool) private _hasRequested;

    event TokensRequested(address indexed user, uint256 amount);
    event TokensDeposited(address indexed user, uint256 amount);

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "TokenFaucet: zero token address");
        require(tokenAddress.code.length > 0, "TokenFaucet: token is not a contract");
        illiniToken = IERC20(tokenAddress);
    }

    function requestTokens() external nonReentrant {
        require(getRemainingTime(msg.sender) == 0, "TokenFaucet: cooldown active");
        require(getFaucetBalance() >= CLAIM_AMOUNT, "TokenFaucet: insufficient balance");
        _hasRequested[msg.sender] = true;
        lastRequestTime[msg.sender] = block.timestamp;
        illiniToken.safeTransfer(msg.sender, CLAIM_AMOUNT);
        emit TokensRequested(msg.sender, CLAIM_AMOUNT);
    }

    function depositTokens(uint256 amount) external nonReentrant {
        require(amount > 0, "TokenFaucet: zero deposit");
        uint256 balanceBefore = getFaucetBalance();
        illiniToken.safeTransferFrom(msg.sender, address(this), amount);
        require(
            getFaucetBalance() == balanceBefore + amount,
            "TokenFaucet: unsupported token behavior"
        );
        emit TokensDeposited(msg.sender, amount);
    }

    function getRemainingTime(address user) public view returns (uint256) {
        if (!_hasRequested[user]) return 0;
        uint256 elapsed = block.timestamp - lastRequestTime[user];
        return elapsed >= COOLDOWN ? 0 : COOLDOWN - elapsed;
    }

    function getFaucetBalance() public view returns (uint256) {
        return illiniToken.balanceOf(address(this));
    }
}
