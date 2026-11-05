// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title Research test token (starter example — edit or replace freely)
/// @notice Plain OpenZeppelin ERC-20. The whole initial supply goes to the deployer.
contract TestToken is ERC20 {
    constructor(uint256 initialSupply) ERC20("Research Token", "RSCH") {
        _mint(msg.sender, initialSupply);
    }
}
