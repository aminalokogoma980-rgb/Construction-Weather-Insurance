# Smart Contract Implementation for Weather-Based Construction Insurance

## Overview

This PR implements two Clarity smart contracts that form the backbone of our parametric construction insurance system:

1. **construction-weather-oracle**: Provides localized weather data for construction sites with automated delay impact calculations.
2. **delay-compensation-processor**: Manages insurance policies and processes compensation payments for weather-caused delays.

## Contract Details

### Construction Weather Oracle

The weather oracle contract serves as the data layer of our insurance system, with capabilities to:

- Register construction sites with geographic coordinates
- Ingest and validate weather data from authorized oracles
- Calculate delay impacts based on site-specific weather thresholds
- Assess severity levels for different weather conditions
- Track affected construction activities

**Key Features:**
- Customizable thresholds for rainfall, wind speed, and temperature
- Severity classification system for weather impacts
- Oracle reputation tracking
- Site-specific impact assessments

### Delay Compensation Processor

The compensation processor handles the financial and policy aspects:

- Policy creation and management
- Automated claims processing based on weather triggers
- Customizable payment rates based on severity
- Daily and total claim limits
- Policy performance metrics tracking

**Key Features:**
- Parametric policy configuration
- Instant payment execution
- Automated severity-based compensation
- Insurance pool management
- Daily claim summaries and metrics

## Technical Implementation

Both contracts implement proper error handling, data validation, and access controls:

- Owner privileges for critical functions
- Input validation for all public functions
- Protection against unauthorized access
- Efficient data storage with maps and variables
- Clear separation of concerns between contracts

The implementation follows a fully parametric model, meaning all compensation is determined automatically by objective weather data rather than subjective damage assessments.

## Testing

Both contracts have been validated with `clarinet check` and pass all syntax and type checks with only expected warnings related to potentially unchecked data (which is handled appropriately in the contract logic).

## Next Steps

Future enhancements could include:
- Cross-contract calls between the oracle and processor
- Integration with real-world weather data feeds
- Enhanced testing for edge cases
- User interface for policy management and claims tracking