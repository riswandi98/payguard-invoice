// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PayeeRegistry — a name -> address book for Confirmation of Payee.
/// @notice QDay's ERC-8004 registry is still in internal testing and is not
///         open for the Aevum Builder Challenge, so PayGuard keeps the
///         name-to-address mapping in its own contract — the pattern the
///         challenge brief sanctions as the substitute.
///
///         Rules enforced here:
///         - One name per address, one address per name. A name owned by
///           somebody else can never be claimed (no squatting takeovers).
///         - Registering a new name releases the caller's old name in the
///           same transaction, so an address never holds two names.
///         - Names are 3–24 characters: lowercase letters, digits, and the
///           separators ".", "-", "_"; a name must start and end with a
///           letter or digit (no leading/trailing separators, which are a
///           classic look-alike trick in payment directories).
contract PayeeRegistry {
    uint256 public constant MIN_NAME_LENGTH = 3;
    uint256 public constant MAX_NAME_LENGTH = 24;

    mapping(string => address) private _ownerOfName;
    mapping(address => string) private _nameOfAddress;

    event NameRegistered(address indexed account, string name);
    event NameChanged(address indexed account, string oldName, string newName);
    event NameReleased(address indexed account, string name);

    error NameTooShort(uint256 length);
    error NameTooLong(uint256 length);
    error InvalidCharacter(uint256 index, bytes1 character);
    error InvalidEdgeCharacter(bool isFirst);
    error NameTaken(string name, address currentOwner);
    error SameName();
    error NoNameRegistered(address account);

    /// @notice Claim `name` for the caller, releasing any name the caller
    ///         currently holds. Reverts if another address owns `name`.
    function register(string calldata name) external {
        _validateName(name);

        address currentOwner = _ownerOfName[name];
        if (currentOwner != address(0) && currentOwner != msg.sender) {
            revert NameTaken(name, currentOwner);
        }

        string memory existing = _nameOfAddress[msg.sender];
        bool hasExisting = bytes(existing).length != 0;
        if (hasExisting && keccak256(bytes(existing)) == keccak256(bytes(name))) {
            revert SameName();
        }

        if (hasExisting) {
            delete _ownerOfName[existing];
        }
        _ownerOfName[name] = msg.sender;
        _nameOfAddress[msg.sender] = name;

        if (hasExisting) {
            emit NameChanged(msg.sender, existing, name);
        } else {
            emit NameRegistered(msg.sender, name);
        }
    }

    /// @notice Give up the caller's registered name, freeing it for others.
    function release() external {
        string memory existing = _nameOfAddress[msg.sender];
        if (bytes(existing).length == 0) revert NoNameRegistered(msg.sender);
        delete _ownerOfName[existing];
        delete _nameOfAddress[msg.sender];
        emit NameReleased(msg.sender, existing);
    }

    /// @notice The address a name resolves to (address(0) if unclaimed).
    function resolve(string calldata name) external view returns (address) {
        return _ownerOfName[name];
    }

    /// @notice The name registered for an address ("" if none).
    function nameOf(address account) external view returns (string memory) {
        return _nameOfAddress[account];
    }

    /// @notice True if `account` is the registered owner of `name`.
    function isNameOwner(string calldata name, address account) external view returns (bool) {
        return _ownerOfName[name] == account && account != address(0);
    }

    function _validateName(string calldata name) internal pure {
        bytes memory b = bytes(name);
        uint256 len = b.length;
        if (len < MIN_NAME_LENGTH) revert NameTooShort(len);
        if (len > MAX_NAME_LENGTH) revert NameTooLong(len);
        for (uint256 i = 0; i < len; i++) {
            bytes1 c = b[i];
            bool isLower = c >= "a" && c <= "z";
            bool isDigit = c >= "0" && c <= "9";
            bool isSeparator = c == "." || c == "-" || c == "_";
            if (!isLower && !isDigit && !isSeparator) {
                revert InvalidCharacter(i, c);
            }
            if (isSeparator && (i == 0 || i == len - 1)) {
                revert InvalidEdgeCharacter(i == 0);
            }
        }
    }
}
