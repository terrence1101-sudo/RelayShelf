import Foundation

/// Fixed, read-only queries. Repository identifiers are supplied as typed variables.
enum GitHubQueries {
    static let stamp = """
    query RelayShelfStamp($owner: String!, $name: String!, $extra: Boolean!, $org: String!, $project: String!, $number: Int!) {
      viewer { login }
      rateLimit { remaining resetAt cost }
      repository(owner:$owner, name:$name) {
        nameWithOwner isPrivate
        issues(first:36,orderBy:{field:UPDATED_AT,direction:DESC}) {
          totalCount nodes { id updatedAt state comments {totalCount} timelineItems {totalCount} assignees(first:20) { nodes{login} } }
        }
        pullRequests(first:18,orderBy:{field:UPDATED_AT,direction:DESC}) { totalCount nodes { ...PullStamp } }
        discussions(first:12,orderBy:{field:UPDATED_AT,direction:DESC}) {
          totalCount nodes { id updatedAt closed comments{totalCount} }
        }
        defaultBranchRef { name target {oid} }
      }
      linked:repository(owner:$org,name:$project) @include(if:$extra) {
        nameWithOwner isPrivate pullRequest(number:$number){ ...PullStamp }
      }
    }
    fragment PullStamp on PullRequest {
      id updatedAt state headRefOid comments{totalCount} timelineItems{totalCount} reviews{totalCount} reviewThreads{totalCount}
      assignees(first:20){nodes{login}}
    }
    """

    static let details = """
    query RelayShelfChanges($owner: String!, $name: String!, $extra: Boolean!, $org: String!, $project: String!, $number: Int!) {
      viewer { login }
      rateLimit { remaining resetAt cost }
      repository(owner: $owner, name: $name) {
        nameWithOwner isPrivate
        issues(first: 36, orderBy: {field: UPDATED_AT, direction: DESC}) {
          totalCount
          nodes {
            id number title url createdAt updatedAt state bodyText author { login ... on User { id } }
            assignees(first: 20) { nodes { login } }
            timelineItems(last: 40, itemTypes: [ASSIGNED_EVENT, UNASSIGNED_EVENT, ISSUE_COMMENT, CLOSED_EVENT, REOPENED_EVENT]) {
              pageInfo { hasPreviousPage }
              nodes {
                __typename
                ...Assignment
                ...Unassignment
                ...Reply
                ...Close
                ...Reopen
              }
            }
          }
        }
        pullRequests(first: 18, orderBy: {field: UPDATED_AT, direction: DESC}) {
          totalCount
          nodes { ...Request }
        }
        discussions(first: 12, orderBy: {field: UPDATED_AT, direction: DESC}) {
          totalCount
          nodes {
            id number title url createdAt updatedAt closed bodyText author { login ... on User { id } }
            comments(last: 24) {
              totalCount
              nodes {
                ...DiscussionReply
                replies(last: 16) { totalCount nodes { ...DiscussionReply } }
              }
            }
          }
        }
        defaultBranchRef {
          name
          target { ... on Commit { history(first: 20) { totalCount nodes { ...Revision } } } }
        }
      }
      linked: repository(owner: $org, name: $project) @include(if: $extra) {
        nameWithOwner isPrivate
        pullRequest(number: $number) { ...Request }
      }
    }
    fragment Assignment on AssignedEvent {
      id createdAt actor { login } assignee { ...on User { login } ...on Bot { login } }
    }
    fragment Unassignment on UnassignedEvent {
      id createdAt actor { login } assignee { ...on User { login } ...on Bot { login } }
    }
    fragment Reply on IssueComment {
      id author { login ... on User { id } } url bodyText createdAt
    }
    fragment DiscussionReply on DiscussionComment {
      id author { login ... on User { id } } url bodyText createdAt
    }
    fragment Close on ClosedEvent { id createdAt actor { login } }
    fragment Reopen on ReopenedEvent { id createdAt actor { login } }
    fragment Revision on Commit {
      oid url committedDate messageHeadline author { user { login } }
    }
    fragment Request on PullRequest {
      id number title url createdAt updatedAt state bodyText author { login ... on User { id } } isDraft
      assignees(first: 20) { nodes { login } }
      timelineItems(last: 40, itemTypes: [ASSIGNED_EVENT, UNASSIGNED_EVENT, ISSUE_COMMENT, CLOSED_EVENT, REOPENED_EVENT, MERGED_EVENT, PULL_REQUEST_REVIEW]) {
        pageInfo { hasPreviousPage }
        nodes {
          __typename
          ...Assignment
          ...Unassignment
          ...Reply
          ...Close
          ...Reopen
          ... on MergedEvent { id createdAt actor { login } }
          ... on PullRequestReview { id createdAt author { login ... on User { id } } url bodyText }
        }
      }
      reviewThreads(last: 16) {
        totalCount
        nodes { id comments(last: 15) { totalCount nodes { id author { login ... on User { id } } url createdAt bodyText } } }
      }
      commits(last: 20) { totalCount nodes { commit { ...Revision } } }
    }
    """

    static func request(_ query:String, config:GitHubConfig) throws -> Data {
        guard config.validationError == nil else { throw GitHubFailure.configuration }
        let owner = config.repository.components(separatedBy:"/")
        let other = (config.link?.repository ?? config.repository).components(separatedBy:"/")
        let variables: [String:Any] = ["owner":owner[0], "name":owner[1], "org":other[0], "project":other[1],
                                       "extra":config.link != nil, "number":config.link?.number ?? 1]
        return try JSONSerialization.data(withJSONObject:["query":query,"variables":variables])
    }
}
