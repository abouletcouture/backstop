## Visual regression POC (BackstopJS)

### Install

npm install

### Set scenarios

Edit scenarios.json (staging = url, prod = referenceUrl)

### Run baseline (prod)

npm run reference

### Compare staging vs prod

npm run test

### If accepted, update baseline

npm run approve
