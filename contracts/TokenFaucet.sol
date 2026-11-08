// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

//* Code Written by Jiwoong Jung (JJ)

//* TokenVault holds ILT deposits and lets users borrow ILT against ETH collateral.
//* Depositors earn interest when borrowers repay their loans.

/*

 The following smart contract will have the capability of the current banking system that allows the following features

 1. Depositing
 2. Collateral
 3. Loaning 
 4. Interest

*/

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

//* Creating Contract Object
contract TokenVault is ReentrancyGuard {
    using SafeERC20 for IERC20;

    //* Interest and loan limits

    uint256 public constant BPS = 10_000; //* Basis points: 10,000 = 100%
    uint256 public constant YEAR = 365 days;
    uint256 public constant ETH_UNIT = 1 ether;

    //* Loan interest is calculated on principal without compounding.
    uint256 public constant BORROW_APR_BPS = 800; //* 8% per year
    uint256 public constant MAX_LTV_BPS = 5_000; //* Borrow up to 50% of collateral value
    uint256 public constant LIQUIDATION_LTV_BPS = 7_500; //* Liquidation allowed above 75% of collateral value
    uint256 public constant LIQUIDATION_BONUS_BPS = 500; //* 5% bonus for the liquidator
    uint256 public constant CLOSE_FACTOR_BPS = 5_000; //* Repay up to 50% of debt per liquidation

    IERC20 public immutable illiniToken;
    address public immutable owner;

    //* ETH price in ILT base units. 2_000 ether means 1 ETH = 2,000 ILT.
    uint256 public ethPriceInILT;

    //* Deposit shares track each user's portion of the vault, separate from ILT balances.
    mapping(address => uint256) public shares;
    uint256 public totalShares;
    uint256 public totalPrincipalBorrowed;

    struct Loan {
        uint256 principal; //* Borrowed ILT before interest
        uint256 accruedInterest; //* Interest recorded so far
        uint256 lastAccrual; //* Last interest update time
        uint256 collateralWei; //* ETH held as collateral
    }

    mapping(address => Loan) public loans;

    //* Vault Events

    event Deposited(address indexed user, uint256 amount, uint256 mintedShares);
    event Withdrawn(address indexed user, uint256 amount, uint256 burnedShares);
    event CollateralAdded(address indexed user, uint256 amountWei);
    event CollateralRemoved(address indexed user, uint256 amountWei);
    event Borrowed(address indexed user, uint256 amount);
    event Repaid(address indexed user, uint256 totalPaid, uint256 interestPaid, uint256 principalPaid);
    event Liquidated(address indexed liquidator, address indexed borrower, uint256 iltRepaid, uint256 ethSeized);
    event ETHPriceUpdated(uint256 oldPrice, uint256 newPrice);

    modifier onlyOwner() {
        require(msg.sender == owner, "TokenVault: not owner");
        _;
    }

    constructor(address tokenAddress, uint256 initialEthPriceInILT) {
        require(tokenAddress != address(0), "TokenVault: invalid token");
        require(tokenAddress.code.length > 0, "TokenVault: token must be a contract");
        require(initialEthPriceInILT > 0, "TokenVault: invalid ETH price");

        illiniToken = IERC20(tokenAddress);
        owner = msg.sender;
        ethPriceInILT = initialEthPriceInILT;
    }

    //* Deposits and withdrawals

    //* Vault assets include borrowed principal. Interest counts only after repayment.
    function totalAssets() public view returns (uint256) {
        return illiniToken.balanceOf(address(this)) + totalPrincipalBorrowed;
    }

    //* A user's share of vault assets. Lent ILT may not be available to withdraw yet.
    function depositBalance(address user) public view returns (uint256) {
        if (totalShares == 0) return 0;
        return (shares[user] * totalAssets()) / totalShares;
    }

    //* Approve this vault on IlliniToken before depositing ILT.
    function deposit(uint256 amount) external nonReentrant returns (uint256 mintedShares) {
        require(amount > 0, "TokenVault: zero deposit");

        uint256 balanceBefore = illiniToken.balanceOf(address(this));
        uint256 assetsBefore = balanceBefore + totalPrincipalBorrowed;

        mintedShares = totalShares == 0
            ? amount
            : (amount * totalShares) / assetsBefore;
        require(mintedShares > 0, "TokenVault: deposit too small");

        shares[msg.sender] += mintedShares;
        totalShares += mintedShares;

        illiniToken.safeTransferFrom(msg.sender, address(this), amount);
        //* The vault must receive the exact ILT amount.
        require(
            illiniToken.balanceOf(address(this)) == balanceBefore + amount,
            "TokenVault: unsupported token behavior"
        );

        emit Deposited(msg.sender, amount, mintedShares);
    }

    //* Withdraw ILT and burn the matching deposit shares.
    function withdraw(uint256 amount) external nonReentrant returns (uint256 burnedShares) {
        require(amount > 0, "TokenVault: zero withdrawal");
        uint256 assets = totalAssets();
        require(totalShares > 0 && assets > 0, "TokenVault: empty vault");

        //* Round up so the withdrawal burns enough shares.
        burnedShares = (amount * totalShares) / assets;
        if ((amount * totalShares) % assets != 0) burnedShares += 1;

        require(burnedShares <= shares[msg.sender], "TokenVault: insufficient deposit");
        require(illiniToken.balanceOf(address(this)) >= amount, "TokenVault: ILT is lent out");

        shares[msg.sender] -= burnedShares;
        totalShares -= burnedShares;

        illiniToken.safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount, burnedShares);
    }

    //* Exchange deposit shares for ILT.
    function redeem(uint256 shareAmount) external nonReentrant returns (uint256 amount) {
        require(shareAmount > 0, "TokenVault: zero shares");
        require(shareAmount <= shares[msg.sender], "TokenVault: insufficient shares");

        amount = (shareAmount * totalAssets()) / totalShares;
        require(amount > 0, "TokenVault: redemption too small");
        require(illiniToken.balanceOf(address(this)) >= amount, "TokenVault: ILT is lent out");

        shares[msg.sender] -= shareAmount;
        totalShares -= shareAmount;

        illiniToken.safeTransfer(msg.sender, amount);
        emit Withdrawn(msg.sender, amount, shareAmount);
    }

    //* ETH collateral operations

    function addCollateral() external payable nonReentrant {
        require(msg.value > 0, "TokenVault: no ETH provided");
        loans[msg.sender].collateralWei += msg.value;
        emit CollateralAdded(msg.sender, msg.value);
    }

    function removeCollateral(uint256 amountWei) external nonReentrant {
        require(amountWei > 0, "TokenVault: zero collateral withdrawal");
        Loan storage loan = loans[msg.sender];
        require(amountWei <= loan.collateralWei, "TokenVault: insufficient collateral");

        _accrueInterest(loan);
        uint256 remaining = loan.collateralWei - amountWei;
        uint256 debt = loan.principal + loan.accruedInterest;
        require(
            debt * BPS <= collateralValueInILT(remaining) * MAX_LTV_BPS,
            "TokenVault: would exceed 50% LTV"
        );

        loan.collateralWei = remaining;
        (bool sent, ) = payable(msg.sender).call{value: amountWei}("");
        require(sent, "TokenVault: ETH transfer failed");

        emit CollateralRemoved(msg.sender, amountWei);
    }

    function collateralValueInILT(uint256 amountWei) public view returns (uint256) {
        return (amountWei * ethPriceInILT) / ETH_UNIT;
    }

    //* Loans and repayments

    //* Total debt includes interest since the last update.
    function debtOf(address borrower) public view returns (uint256) {
        Loan storage loan = loans[borrower];
        uint256 debt = loan.principal + loan.accruedInterest;
        if (loan.principal != 0 && loan.lastAccrual != 0) {
            uint256 elapsed = block.timestamp - loan.lastAccrual;
            debt += (loan.principal * BORROW_APR_BPS * elapsed) / (BPS * YEAR);
        }
        return debt;
    }

    function borrow(uint256 amount) external nonReentrant {
        require(amount > 0, "TokenVault: zero loan");
        require(totalShares > 0, "TokenVault: no depositors");
        require(illiniToken.balanceOf(address(this)) >= amount, "TokenVault: insufficient liquidity");

        Loan storage loan = loans[msg.sender];
        _accrueInterest(loan);
        uint256 debtAfter = loan.principal + loan.accruedInterest + amount;
        require(
            debtAfter * BPS <= collateralValueInILT(loan.collateralWei) * MAX_LTV_BPS,
            "TokenVault: borrow exceeds 50% LTV"
        );

        loan.principal += amount;
        totalPrincipalBorrowed += amount;

        illiniToken.safeTransfer(msg.sender, amount);
        emit Borrowed(msg.sender, amount);
    }

    //* Repay interest first, then principal. Paid interest increases deposit share value.
    function repay(uint256 requestedAmount) external nonReentrant returns (uint256 actuallyPaid) {
        require(requestedAmount > 0, "TokenVault: zero repayment");
        Loan storage loan = loans[msg.sender];
        _accrueInterest(loan);

        uint256 debt = loan.principal + loan.accruedInterest;
        require(debt > 0, "TokenVault: no loan");
        actuallyPaid = requestedAmount > debt ? debt : requestedAmount;

        (uint256 interestPaid, uint256 principalPaid) = _applyRepayment(loan, actuallyPaid);

        uint256 balanceBefore = illiniToken.balanceOf(address(this));
        illiniToken.safeTransferFrom(msg.sender, address(this), actuallyPaid);
        require(
            illiniToken.balanceOf(address(this)) == balanceBefore + actuallyPaid,
            "TokenVault: unsupported token behavior"
        );

        emit Repaid(msg.sender, actuallyPaid, interestPaid, principalPaid);
    }

    //* Liquidation

    //* Anyone can repay part of an unhealthy loan for ETH collateral plus a 5% bonus.
    function liquidate(address borrower, uint256 repayAmount) external nonReentrant {
        require(repayAmount > 0, "TokenVault: zero liquidation");
        Loan storage loan = loans[borrower];
        _accrueInterest(loan);
        uint256 debt = loan.principal + loan.accruedInterest;
        require(debt > 0, "TokenVault: no debt");

        uint256 collateralValue = collateralValueInILT(loan.collateralWei);
        require(
            debt * BPS > collateralValue * LIQUIDATION_LTV_BPS,
            "TokenVault: loan is healthy"
        );

        uint256 maxRepayment = (debt * CLOSE_FACTOR_BPS) / BPS;
        if (maxRepayment == 0) maxRepayment = debt;
        require(repayAmount <= maxRepayment, "TokenVault: exceeds close factor");

        //* Convert the ILT repayment into ETH collateral in wei.
        uint256 ethToSeize =
            (repayAmount * (BPS + LIQUIDATION_BONUS_BPS) * ETH_UNIT) /
            (ethPriceInILT * BPS);
        require(ethToSeize > 0, "TokenVault: liquidation too small");
        require(ethToSeize <= loan.collateralWei, "TokenVault: insufficient ETH collateral");

        _applyRepayment(loan, repayAmount);
        loan.collateralWei -= ethToSeize;

        uint256 balanceBefore = illiniToken.balanceOf(address(this));
        illiniToken.safeTransferFrom(msg.sender, address(this), repayAmount);
        require(
            illiniToken.balanceOf(address(this)) == balanceBefore + repayAmount,
            "TokenVault: unsupported token behavior"
        );

        (bool sent, ) = payable(msg.sender).call{value: ethToSeize}("");
        require(sent, "TokenVault: ETH transfer failed");
        emit Liquidated(msg.sender, borrower, repayAmount, ethToSeize);
    }

    //* Demo only: the owner sets the ETH price. This is unsafe for real lending.
    function setEthPriceInILT(uint256 newPrice) external onlyOwner {
        require(newPrice > 0, "TokenVault: invalid ETH price");
        uint256 oldPrice = ethPriceInILT;
        ethPriceInILT = newPrice;
        emit ETHPriceUpdated(oldPrice, newPrice);
    }

    //* Internal Accounting

    function _accrueInterest(Loan storage loan) private {
        if (loan.lastAccrual == 0) {
            loan.lastAccrual = block.timestamp;
            return;
        }
        if (loan.principal != 0) {
            uint256 elapsed = block.timestamp - loan.lastAccrual;
            loan.accruedInterest +=
                (loan.principal * BORROW_APR_BPS * elapsed) / (BPS * YEAR);
        }
        loan.lastAccrual = block.timestamp;
    }

    function _applyRepayment(Loan storage loan, uint256 amount)
        private
        returns (uint256 interestPaid, uint256 principalPaid)
    {
        interestPaid = amount > loan.accruedInterest ? loan.accruedInterest : amount;
        loan.accruedInterest -= interestPaid;
        principalPaid = amount - interestPaid;
        loan.principal -= principalPaid;
        totalPrincipalBorrowed -= principalPaid;
    }

    //* Use addCollateral() so ETH is recorded under the sender.
    receive() external payable {
        revert("TokenVault: use addCollateral");
    }
}