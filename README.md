# Mentornet - Decentralized Mentorship Matching Protocol

A token-staking based mentorship matching protocol built on Stacks blockchain using Clarity smart contracts.

## Overview

Mentornet enables a decentralized marketplace for mentorship where both mentors and mentees stake tokens to participate. The protocol matches mentors with mentees, manages mentorship sessions, and includes a reputation system with ratings and feedback.

## Features

- **Token Staking**: Mentors and mentees must stake STX tokens to participate
- **Queue System**: Mentees join a queue and get matched with available mentors
- **Session Management**: Track mentorship sessions with start/end blocks
- **Rating System**: Both parties can rate each other after sessions
- **Slash Protection**: Protocol owner can slash stakes for bad behavior
- **Reputation Tracking**: Average ratings calculated for all users

## Contract Constants

- **Minimum Mentor Stake**: 1,000,000 microSTX (1 STX)
- **Minimum Mentee Stake**: 500,000 microSTX (0.5 STX)
- **Session Duration**: 1,008 blocks (~1 week)
- **Maximum Rating**: 5 stars
- **Slash Percentage**: 20% of staked amount

## Public Functions

### Registration

#### `register-mentor`
```clarity
(register-mentor (expertise (string-ascii 50)))
```
Register as a mentor by staking the minimum amount and providing expertise description.

#### `register-mentee`
```clarity
(register-mentee (seeking (string-ascii 50)))
```
Register as a mentee by staking the minimum amount and describing what you're seeking.

### Session Management

#### `create-session`
```clarity
(create-session (mentee principal))
```
Mentor creates a new mentorship session with a specific mentee.

#### `complete-session`
```clarity
(complete-session (session-id uint))
```
Mark a session as completed (can be called by either mentor or mentee).

### Rating System

#### `rate-session`
```clarity
(rate-session (session-id uint) (rating uint) (feedback (string-ascii 200)))
```
Rate your counterpart after a completed session (1-5 stars with optional feedback).

### Administrative

#### `slash-stake`
```clarity
(slash-stake (session-id uint) (violator principal))
```
Protocol owner can slash 20% of a user's stake for bad behavior.

#### `withdraw-stake`
```clarity
(withdraw-stake)
```
Users can withdraw their staked tokens when not in active sessions.

## Read-Only Functions

### Data Retrieval

#### `get-mentor`
```clarity
(get-mentor (mentor principal))
```
Get mentor profile information.

#### `get-mentee`
```clarity
(get-mentee (mentee principal))
```
Get mentee profile information.

#### `get-session`
```clarity
(get-session (session-id uint))
```
Get session details by ID.

#### `get-rating`
```clarity
(get-rating (session-id uint) (rater principal))
```
Get rating and feedback for a specific session.

#### `get-user-rating`
```clarity
(get-user-rating (user principal))
```
Get cumulative rating data for a user.

#### `get-protocol-stats`
```clarity
(get-protocol-stats)
```
Get overall protocol statistics.

#### `calculate-average-rating`
```clarity
(calculate-average-rating (user principal))
```
Calculate average rating for a user.

## Usage Flow

1. **Mentor Registration**: Stake STX and provide expertise
2. **Mentee Registration**: Stake STX and describe learning goals
3. **Session Creation**: Mentor selects mentee from queue
4. **Session Duration**: 1,008 blocks of mentorship
5. **Session Completion**: Either party marks session complete
6. **Rating Exchange**: Both parties rate each other
7. **Stake Management**: Withdraw when not in active sessions

## Development

### Prerequisites
- Clarinet CLI
- Node.js and npm

### Testing
```bash
npm test
```

### Build and Deploy
```bash
clarinet check
clarinet deploy
```

## Error Codes

- `u1`: Owner only function
- `u2`: Resource not found
- `u3`: Unauthorized action
- `u4`: Resource already exists
- `u5`: Insufficient stake
- `u6`: Invalid parameters
- `u7`: Session is active
- `u8`: Session not active
- `u9`: Invalid rating
- `u10`: Cannot rate self

## Security Considerations

- All stakes are held in the contract until withdrawal
- Only protocol owner can slash stakes
- Users cannot rate themselves
- Sessions have time-based constraints
- Rating validation prevents invalid scores

## License

MIT License
