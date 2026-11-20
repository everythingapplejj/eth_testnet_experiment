// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @notice INTENTIONALLY UNSAFE: any caller may use allowances granted to this lab.
/// Use only disposable ILT and developer-controlled local/testnet accounts.
contract ApprovalSecurityLab is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable illiniToken;
    event Observation(
        address indexed from,
        address indexed to,
        uint256 amount,
        uint256 allowanceBefore,
        uint256 allowanceAfter,
        uint256 balanceBefore,
        uint256 balanceAfter,
        uint256 recipientBefore,
        uint256 recipientAfter
    );

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "ApprovalSecurityLab: zero token address");
        require(tokenAddress.code.length > 0, "ApprovalSecurityLab: token is not a contract");
        illiniToken = IERC20(tokenAddress);
    }

    function executeApprovedTransfer(address from, address to, uint256 amount)
        external
        nonReentrant
    {
        uint256 allowanceBefore = checkAllowance(from);
        uint256 balanceBefore = illiniToken.balanceOf(from);
        uint256 recipientBefore = illiniToken.balanceOf(to);
        illiniToken.safeTransferFrom(from, to, amount);
        emit Observation(
            from,
            to,
            amount,
            allowanceBefore,
            checkAllowance(from),
            balanceBefore,
            illiniToken.balanceOf(from),
            recipientBefore,
            illiniToken.balanceOf(to)
        );
    }

    function checkAllowance(address user) public view returns (uint256) {
        return illiniToken.allowance(user, address(this));
    }
}
