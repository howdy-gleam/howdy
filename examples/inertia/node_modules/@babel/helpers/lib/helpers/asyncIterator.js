"use strict";

Object.defineProperty(exports, "__esModule", {
  value: true
});
exports.default = _asyncIterator;
function _asyncIterator(iterable) {
  var method,
    async,
    sync,
    retry = 2;
  if (typeof Symbol !== "undefined") {
    async = Symbol.asyncIterator;
    sync = Symbol.iterator;
  }
  while (retry--) {
    if (async && (method = iterable[async]) != null) {
      return method.call(iterable);
    }
    if (sync && (method = iterable[sync]) != null) {
      return new AsyncFromSyncIterator(method.call(iterable));
    }
    async = "@@asyncIterator";
    sync = "@@iterator";
  }
  throw new TypeError("Object is not async iterable");
}
function AsyncFromSyncIterator(s) {
  AsyncFromSyncIterator = function (s) {
    this.s = s;
    this.n = s.next;
  };
  AsyncFromSyncIterator.prototype = {
    s: null,
    n: null,
    next: function () {
      return AsyncFromSyncIteratorContinuation(this.n.apply(this.s, arguments), this.s);
    },
    return: function (value) {
      var ret = this.s["return"];
      if (ret === undefined) {
        return Promise.resolve({
          value: value,
          done: true
        });
      }
      return AsyncFromSyncIteratorContinuation(ret.apply(this.s, arguments));
    },
    throw: function () {
      var s = this.s;
      var thr = s["throw"];
      if (thr === undefined) {
        return new Promise(function (_, reject) {
          closeSyncIterator(s);
          reject(new TypeError("The iterator does not provide a 'throw' method"));
        });
      }
      return AsyncFromSyncIteratorContinuation(thr.apply(s, arguments), s);
    }
  };
  function AsyncFromSyncIteratorContinuation(r, s) {
    if (Object(r) !== r) {
      return Promise.reject(new TypeError(r + " is not an object."));
    }
    var done = r.done,
      value = r.value,
      p;
    try {
      p = Promise.resolve(value);
    } catch (e) {
      if (s && !done) {
        try {
          closeSyncIterator(s);
        } catch (_) {}
      }
      return Promise.reject(e);
    }
    return p.then(function (value) {
      return {
        value: value,
        done: done
      };
    }, s && !done ? function (e) {
      try {
        closeSyncIterator(s);
      } catch (_) {}
      throw e;
    } : undefined);
  }
  function closeSyncIterator(s) {
    var ret = s["return"];
    if (ret != null) ret.call(s);
  }
  return new AsyncFromSyncIterator(s);
}

//# sourceMappingURL=asyncIterator.js.map
