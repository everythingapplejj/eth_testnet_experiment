// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

//* Code by Jiwoong Jung (JJ)

//* This one is inspired by the timelock that we have learned in BTC. 

// IlliniToken Project — Program 7: TokenTimelock.sol (Time-Locked Tokens)
//
// Objective:
// Lock ILT for a beneficiary until an unlock timestamp, block early withdrawals,
// and support multiple independent locks.
//
// TODO: Implement this assignment yourself. See "Program 7" in README.md for the
// functional requirements, expected functions, and suggested test cases.


//* Functions that is needed from the IlliniToken
interface IlliniToken {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}


contract TokenTimelock {
    IlliniToken public immutable illiniToken;

    struct Lock {
        address depositor;     //* Who created and funded the lock 
        address beneficiary;   //* WHo can withdraw the ILT 
        uint256 amount;        //* Amount in the smallest ILT units
        uint256 unlockTime;    //* Unix timestamp when withdrawal is allowed
        bool withdrawn;        //* Prevents withdrawing the same lock twice
    }

    Lock [] private _locks;

    mapping(address => uint256[]) private _beneficiaryLockIds;

    bool private _entered;

    event LockCreated(
        uint256 indexed lockId,
        address indexed depositor,
        address indexed beneficiary,
        uint256 amount,
        uint256 unlockTime
    );

    event LockWithdrawn(
        uint256 indexed lockId,
        address indexed beneficiary,
        uint256 amount
    );

    modifier nonReentrant() {
        require(!_entered, "TokenTimelock: reentrant call");
        _entered = true;
        _;
        _entered = false;
    }

    constructor(address tokenAddress) {
        require(tokenAddress != address(0), "TokenTimeLock: zero token address");
        require(tokenAddress.code.length > 0, "TokenTimeLock: token is not a contract");
        illiniToken = IlliniToken(tokenAddress);
    }
    
    //* 1. In IlliniToken.sol, approve this contract to spend "amount" ILT
    //* 2. Cal createLock to move the tokens into this contract
    //* 3. the depositor and the benficairy may be differnet address

    function createLock(address beneficiary, uint256 amount, uint256 unlockTime) 
     external nonReentrant returns(uint256 lockId)
    {
        require(beneficiary != address(0), "TokenTimelock: zero beneficiary");
        require(amount > 0, "TokenTimeLock: zero amount");
        require(unlockTime > block.timestamp, "TokenTimelock: unlock must be in future");


        //* Record the new lock if the transfer fails, then the entire transaction revers , including the storage changes

        lockId = _locks.length;
        _locks.push(Lock({
            depositor: msg.sender,
            beneficiary: beneficiary,
            amount: amount, 
            unlockTime: unlockTime, 
            withdrawn: false
        }));

        _beneficiaryLockIds[beneficiary].push(lockId); 

        uint256 balanceBefore = illiniToken.balanceOf(address(this));
        require(
            illiniToken.transferFrom(msg.sender, address(this), amount), "TokenTimelock: transferFrom failed"
        );
        require(
            illiniToken.balanceOf(address(this)) == balanceBefore + amount, "TokenTimelock: unsupported token transfer behavior"
        );

        emit LockCreated(lockId, msg.sender, beneficiary, amount, unlockTime);
    } 

    function getLock(uint256 lockId) external view returns (Lock memory) {
        require(lockId < _locks.length, "TokenTimelock: invalid lock ID");
        return _locks[lockId];
    }
    
    function getLockCount() external view returns (uint256) {
        return _locks.length;
    
    }

    function getBeneficiaryLockIds(address beneficiary) external view returns (uint256[] memory) {
        return _beneficiaryLockIds[beneficiary];
    }

    function withdraw(uint256 lockId) external nonReentrant {
        require(lockId < _locks.length, "TokenTimelock: invalid lock ID");

        Lock storage userLock = _locks[lockId];
        require(msg.sender == userLock.beneficiary, "TokenTimelock: not beneficiary");
        require(block.timestamp >= userLock.unlockTime, "TokenTimelock: still locked");
        require(!userLock.withdrawn, "TokenTimelock: already withdrawn");

        //* Updating states before transferrring tokens to prevent double spending or double withdrawal

        userLock.withdrawn = true;
        require(
            illiniToken.transfer(userLock.beneficiary, userLock.amount),
            "TokenTimelock: transfer failed"
        );

        emit LockWithdrawn(lockId, userLock.beneficiary, userLock.amount);
    }
}
