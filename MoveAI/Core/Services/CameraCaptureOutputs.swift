/// Keep successfully attached outputs between configuration attempts. A preview alone isn't enough
/// to record: both the movie output and the frame stream must be attached.
struct CameraCaptureOutputs<Movie, Frames> {
    private(set) var movie: Movie?
    private(set) var frames: Frames?
    var isReady: Bool { movie != nil && frames != nil }

    enum Failure { case movie, frames }

    mutating func attachMissing(movie attachMovie: () -> Movie?, frames attachFrames: () -> Frames?) -> Failure? {
        if movie == nil {
            guard let newMovie = attachMovie() else { return .movie }
            movie = newMovie
        }
        if frames == nil {
            guard let newFrames = attachFrames() else { return .frames }
            frames = newFrames
        }
        return nil
    }
}
