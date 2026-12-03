(ns app.core
  (:require [clojure.string :as str]
            [clojure.set :as set]))

(defn greet [who]
  (str "Hello, " (str/capitalize who) "!"))

(defn unused-arg [x y]
  (* 2 x))

(defn -main [& _args]
  (println (greet "clojure")))
