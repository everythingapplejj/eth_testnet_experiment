// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract TokenEscrow is ReentrancyGuard {
    using SafeERC20 for IERC20;

    IERC20 public immutable illiniToken;
    enum Status {
        Funded,
        Released,
        Refunded
    }

    struct Escrow {
        address buyer;
        address seller;
        uint256 amount;
        uint256 deadline;
        Status status;
    }
    Escrow[] public escrows;
    event Created(
        uint256 indexed id,
        address indexed buyer,
        address indexed seller,
        uint256 amount,
        uint256 deadline
    );
    event Settled(uint256 indexed id, Status status);

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "TokenEscrow: zero token address");
        require(tokenAddress.code.length > 0, "TokenEscrow: token is not a contract");
        illiniToken = IERC20(tokenAddress);
    }

    function createEscrow(address seller, uint256 amount, uint256 deadline)
        external
        nonReentrant
        returns (uint256 id)
    {
        require(
            seller != address(0) && seller != msg.sender && amount > 0
                && deadline > block.timestamp,
            "TokenEscrow: invalid escrow"
        );
        id = escrows.length;
        escrows.push(Escrow(msg.sender, seller, amount, deadline, Status.Funded));
        uint256 balanceBefore = illiniToken.balanceOf(address(this));
        illiniToken.safeTransferFrom(msg.sender, address(this), amount);
        require(
            illiniToken.balanceOf(address(this)) == balanceBefore + amount,
            "TokenEscrow: unsupported token behavior"
        );
        emit Created(id, msg.sender, seller, amount, deadline);
    }

    function confirmDelivery(uint256 id) external nonReentrant {
        require(id < escrows.length, "TokenEscrow: invalid escrow ID");
        Escrow storage e = escrows[id];
        require(msg.sender == e.buyer, "TokenEscrow: only buyer");
        require(
            e.status == Status.Funded && block.timestamp < e.deadline, "TokenEscrow: not releasable"
        );
        e.status = Status.Released;
        illiniToken.safeTransfer(e.seller, e.amount);
        emit Settled(id, e.status);
    }

    /// @notice Buyer only, at or after the deadline; no seller or stranger may refund.
    function requestRefund(uint256 id) external nonReentrant {
        require(id < escrows.length, "TokenEscrow: invalid escrow ID");
        Escrow storage e = escrows[id];
        require(msg.sender == e.buyer, "TokenEscrow: only buyer");
        require(
            e.status == Status.Funded && block.timestamp >= e.deadline,
            "TokenEscrow: not refundable"
        );
        e.status = Status.Refunded;
        illiniToken.safeTransfer(e.buyer, e.amount);
        emit Settled(id, e.status);
    }

    function getEscrowStatus(uint256 id) external view returns (Status) {
        require(id < escrows.length, "TokenEscrow: invalid escrow ID");
        return escrows[id].status;
    }
}
