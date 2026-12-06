# Your own real feeds

`FeedParserTests.parsesTheSavedRealFeeds` parses every `.xml` file in this folder and checks
that each has a title, episodes with a guid and an audio address, dates on at least 90% of the
episodes, and no duplicate guids. The repository ships no feeds here, so the test is skipped.

To run it, save one or more public podcast feeds here, for example:

    curl -sL -o example.xml "<a podcast's RSS feed address>"

Then run `swift test`. Do not commit the feed files.
