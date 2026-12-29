import Foundation

/// The approval read never includes a draft body. Each mutation takes a single typed input.
enum GitHubPostQueries {
    static let check = """
    query RelayCheck($subject:ID!, $event:ID!, $hasEvent:Boolean!, $login:String!, $assign:Boolean!, $line:Boolean!) {
      viewer { login }
      target: node(id:$subject) {
        __typename id
        ... on Issue {
          number url title state locked viewerCanAssign repository { nameWithOwner isPrivate }
          assignees(first:20) { nodes { id login } }
        }
        ... on PullRequest {
          number url title locked repository { nameWithOwner isPrivate }
          reviews(first:1,states:[PENDING]) @include(if:$line) { totalCount }
          reviewThreads(last:16) @include(if:$line) {
            nodes { id viewerCanReply comments(last:15) { nodes { id } } }
          }
        }
        ... on Discussion { number url title locked repository { nameWithOwner isPrivate } }
      }
      original: node(id:$event) @include(if:$hasEvent) {
        __typename id
        ... on IssueComment {
          author { login ... on User { id } } issue { id } linkedPull:pullRequest { id }
        }
        ... on PullRequestReview { author { login ... on User { id } } pullRequest { id } }
        ... on PullRequestReviewComment { author { login ... on User { id } } pullRequest { id } }
        ... on DiscussionComment {
          author { login ... on User { id } }
          discussion { id repository { nameWithOwner isPrivate } }
          replyTo { id }
        }
      }
      person: user(login:$login) @include(if:$assign) { id login }
    }
    """

    static let postComment = """
    mutation RelayComment($input:AddCommentInput!) {
      result:addComment(input:$input) {
        clientMutationId subject { id }
        commentEdge { node {
          id url body bodyText createdAt author { login ... on User { id } }
        } }
      }
    }
    """
    static let postDiscussion = """
    mutation RelayDiscussion($input:AddDiscussionCommentInput!) {
      result:addDiscussionComment(input:$input) {
        clientMutationId
        comment {
          id url body bodyText createdAt author { login ... on User { id } }
          discussion { id } replyTo { id }
        }
      }
    }
    """
    static let postReviewReply = """
    mutation RelayReview($input:AddPullRequestReviewThreadReplyInput!) {
      result:addPullRequestReviewThreadReply(input:$input) {
        clientMutationId
        comment {
          id url body bodyText createdAt author { login ... on User { id } }
          pullRequest { id } state
        }
      }
    }
    """
    static let assign = """
    mutation RelayAssign($input:AddAssigneesToAssignableInput!) {
      result:addAssigneesToAssignable(input:$input) {
        clientMutationId
        assignable { ... on Issue { id url assignees(first:20) { nodes { id login } } } }
      }
    }
    """

    static func checkRequest(_ draft:GitHubSubmission) throws -> Data {
        try draft.validate()
        let variables:[String:Any] = [
            "subject":draft.thread.id,"hasEvent":draft.event != nil,"event":draft.event?.id ?? draft.thread.id,
            "login":draft.assignee ?? draft.viewer,"assign":draft.assignee != nil,
            "line":draft.event?.action == .reviewComment
        ]
        return try JSONSerialization.data(withJSONObject:["query":check,"variables":variables])
    }

    static func mutation(_ draft:GitHubSubmission, checked:GitHubPostCheck) throws -> Data {
        let query:String
        var input:[String:Any]=["clientMutationId":draft.id.uuidString]
        if draft.assignee != nil {
            guard let id=checked.userID else {throw GitHubWriteError.login}
            query=assign
            input["assignableId"]=draft.thread.id
            input["assigneeIds"]=[id]
        } else {
            input["body"]=draft.body
            switch draft.thread.kind {
            case .issue,.pull:
                if let id=checked.reviewID {
                    query=postReviewReply
                    input["pullRequestReviewThreadId"]=id
                } else {
                    query=postComment
                    input["subjectId"]=draft.thread.id
                }
            case .discussion:
                query=postDiscussion
                input["discussionId"]=draft.thread.id
                if let id=checked.parentID {input["replyToId"]=id}
            case .branch:throw GitHubWriteError.changed
            }
        }
        return try JSONSerialization.data(withJSONObject:["query":query,"variables":["input":input]])
    }
}
