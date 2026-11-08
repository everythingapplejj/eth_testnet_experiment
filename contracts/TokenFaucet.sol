// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;


//* Code Written by Jiwoong Jung (JJ)

//* This codebase is about TokenVault, where is it a smart contract that acts like a bank vault for Illini Token.

/*

 On top of basic ILT, we will have the following features:

 1. Earn Interest on Deposits

 2. Borrow ILT

 3. Charge interest on loans

 4. Repay loans

 5. Collateral and Liquidation 

*/

//* Check 

// IlliniToken Project — Program 2: TokenFaucet.sol (Token Distribution)
//
// Objective:
// Distribute 100 free ILT per request, enforcing a 24-hour cooldown per wallet
// and checking that the faucet holds enough tokens.
//
// TODO: Implement this assignment yourself. See "Program 2" in README.md for the
// functional requirements, expected functions, and suggested test cases.


import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract TokenVault is ReentrancyGuard {

    uint256 public constant BPS = 10_000;
    uint256 public constant YEAR = 365 days;
    uint256 public constant ETH_UNIT = 1 ether;


    //* Annual interest is simple and accrues on loan principal.

    uint256 public constant BORROW_APR_BPS = 800; // 8% per year 
    uint256 public constant MAX_LTV_BPS = 5_000; // Borrow at most 50% of collateral value
    uint256 public constant LIQUIDATION_LTV_BPS = 7_500; // Liquidatable over 75%
    uint256 public constant LIQUIDATION_BONUS_BPS = 500; // 5% extra ETH to liquidator
    uint256 public constant CLOSE_FACTOR_BPS = 5_000; // At most 50% debt per liquidation 


    IERC20 public immutable illinitoken;
    address public immutable owner; 

    //* Number of smallest ILT units that the demo considers one ETH to be worth
    //* With 18-decimal ILT: 2_000 ether means 1 ETH = 2,000 ILT.


    uint256 public ethPriceInILT; 

    //* Depositors hold proportional shares to the vault's ILT assets 
    //* Shares are distict from the ERC-20 balances in IlliniToken.sol

    mapping(address => uint256) public shares;
    uint256 public totalShares;
    uint256 public totalPrincipalBorrowed;

    struct Loan {
        uint256 principal;          //* ITL borrowed, excluding accured interest
        uint256 accruedInterest;    //* ILT interest calculated on past interactions
        uint256 lastAccrual;        //* Timestamp of last interest calculation 
        uint256 collateralWei;      //* ETH pledged as collateral
    }

    mapping(address => Loan) public loan;


    //* These are the functions for the banking
    event Deposited(address indexed user, uint256 amount, uint256 mintedShares);
    event WithDrawn(address indexed user, uint256 amount, uint256 burnedShares); 
    event CollateralAdded(address indexed user, uint256 amountWei);
    event CollateralRemoved(address indexed user, uint256 amountWei);
    event Borrowed(address indexed user, uint256 amount);
    event Repaid(address indexed user, uint256 totalPaid, uint256 interestPaid, uint256 principalPaid);
    event Liquidated(address indexed liquidator, address indexed borrower, uint256 iltRepaid, uint256 ethSeized);
    event ETHPriceUpdated(uint256 oldPrice, uint256 newPrice);


    modifier onlyOwner() {
        require(msg.sender = owner, "TokenVault: not owner");
        _;
    }

    constructor(address tokenAddress, uint256 initialEthPriceInILT) {
        require(tokenAddress !=  address(0), "TokenVault: invalid token");
        require(tokenAddress.code.length > 0, "TokenVault: token must be a contract");
        require(initialEthPriceInILT > 0, "TokenVault: invalid ETH price");

        illinitoken = IERC20(tokenAddress);
        owner = msg.sender; 
        ethPriceInILT = initialEthPriceInILT;
        
    }

    //* Deposits and interest earned by depositors

    function totalAssets() public view returns (uint256) {
        return illinitoken.balanceOf(address(this)) + totalPrincipalBorrowed;
    }

    function depositBalance(address user) public view returns (uint256) {
        if(totalShares = 0) {
            return 0;
        }

        return (shares[user] * totalAssets()) / totalShares;
    }

    function deposit(uint256 amount) external nonReentrant returns (uint256 mintedShares) { 
        require(amount > 0, "TokenVault: zero deposit");

        uint256 balanaceBefore = illinitoken.balanceOf(address(this));
        uint256 assetsBefore = balanaceBefore + totalPrincipalBorrowed;

        mintedShares = totalShares == 0
            ? amount
            : (amount * totalShares) / assetsBefore;

        require(mintedShares > 0, "TokenVault: deposit too small");

        shares[msg.sender] += mintedShares;
        totalShares += mintedShares;

        illinitoken.safeTransferFrom(msg.sender, address(this), amount);

        require(
            illinitoken.balanceOf(address(this)) == balanaceBefore + amount,
            "TokenVault: unsupported token behavior"
        );

        emit Deposited(msg.sender, amount, mintedShares); 
    }
    

    function withdraw(uint256 amount) external nonReentrant returns(uint256 burnedShares) {
        require(amount > 0, "TokenVault: zero withdrawal");
        uint256 assets = totalAssets();
        require(totalShares > 0 && assets > 0, "TokenVault: empty vault");

        burnedShares = (amount * totalShares) / assets;
        if((amount * totalShares) % assets != 0) {
            burnedShares += 1;
        }

        require(burnedShares <= shares[msg.sender], "TokenVault: insufficent deposit");
        require(illitoken.balanceOf(address(this)) >= amount, "TokenVault: ILT is lent out");

        shares[msg.sender] -= burnedShares;
        totalShares -= burnedShares;

        illinitoken.safeTransfer(msg.sender, amount);
        emit WithDrawn(msg.sender, amount, burnedShares);

    }

    function redeem(uint256 shareAmount) external nonReentrant returns (uint256 amount) {

        require();
        require();

        amount = (shareAmount * totalAssets()) / totalShares; 
        require(amount > 0, "TokenVault: zero shares");
        require(shareAmount <= shares[msg.sender], "TokenVault: insufficient shares");

        amount = (shareAmount * totalAssets()) / totalShares;

        require(amount > 0, "TokenVault: redeption too small");
        require(illinitoken.balanceOf(address(this)) >= amount, "TokenVault: ILT is lent out");

        shares[msg.sender] -= shareAmount;
        totalShares -= shareAmount;


        illinitoken.safeTransfer(msg.sender, amount);
        emit WithDrawn(msg.sender, amount, shareAmount);
    }

    function addCollateral() external payable nonReentrant {
        require(msg.value > 0, "TokenVault: no ETH provided");
        loan[msg.sender].collateralWei += msg.value;
        emit CollateralAdded(msg.sender, msg.value);
    }




}